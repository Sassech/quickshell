import QtQuick
import QtTest
import "../../Components/notification-model.js" as NotifModel

// Pure helpers behind the notification toast (timeout, icon resolution, dedupe).
// Run: bash scripts/tests/qml.test.sh
TestCase {
    name: "NotificationModel"

    function test_normalize_body_drops_blank_lines() {
        // WhatsApp Web manda "web.whatsapp.com" + lineas vacias + el mensaje.
        compare(NotifModel.normalizeBody("web.whatsapp.com\n\nMms y eso?"), "web.whatsapp.com\nMms y eso?")
        compare(NotifModel.normalizeBody("  a  \r\n\r\n b \n\n"), "a\nb")
        compare(NotifModel.normalizeBody(""), "")
        compare(NotifModel.normalizeBody(undefined), "")
    }

    function test_critical_notifications_still_auto_expire() {
        // Critica = mismo timeout que el resto; solo cambia el acento visual.
        compare(NotifModel.timeoutMs(5, 4000, true), 5000)
        compare(NotifModel.timeoutMs(0, 4000, true), 4000)
    }

    function test_missing_or_broken_expire_timeout_uses_the_configured_default() {
        compare(NotifModel.timeoutMs(0, 4000, false), 4000)
        compare(NotifModel.timeoutMs(undefined, 4000, false), 4000)
        compare(NotifModel.timeoutMs("nope", 4000, false), 4000)
        compare(NotifModel.timeoutMs(-3, 4000, false), 4000)
    }

    function test_expire_timeout_is_seconds_and_respects_the_bounds() {
        compare(NotifModel.timeoutMs(5, 4000, false), 5000)
        compare(NotifModel.timeoutMs(0.1, 4000, false), 1000)
        compare(NotifModel.timeoutMs(600, 4000, false), 30000)
    }

    function test_empty_icon_has_no_source() {
        compare(NotifModel.iconSource(""), "")
        compare(NotifModel.iconSource(undefined), "")
        compare(NotifModel.iconSource(null), "")
    }

    function test_emoji_and_glyphs_are_not_icon_sources() {
        compare(NotifModel.iconSource("☕"), "")
        compare(NotifModel.iconSource("🔔"), "")
        compare(NotifModel.iconSource("not an icon"), "")
    }

    function test_theme_icon_names_are_resolved_through_the_icon_provider() {
        compare(NotifModel.iconSource("spotify"), "image://icon/spotify")
        compare(NotifModel.iconSource("google-chrome"), "image://icon/google-chrome")
        compare(NotifModel.iconSource("image://theme/spotify"), "image://icon/spotify")
        compare(NotifModel.iconSource("image://icon/spotify"), "image://icon/spotify")
    }

    function test_absolute_and_remote_paths_pass_through() {
        compare(NotifModel.iconSource("/usr/share/icons/foo.png"), "file:///usr/share/icons/foo.png")
        compare(NotifModel.iconSource("file:///tmp/foo.png"), "file:///tmp/foo.png")
        compare(NotifModel.iconSource("https://example.com/foo.png"), "https://example.com/foo.png")
    }

    function test_custom_icon_paths_are_rebuilt_as_files() {
        compare(NotifModel.iconSource("image://icon/spotify-linux-32?path=/usr/share/spotify/icons"),
                "file:///usr/share/spotify/icons/spotify-linux-32.png")
        compare(NotifModel.iconSource("spotify?path=/opt/spotify/icons"),
                "file:///opt/spotify/icons/spotify.png")
        compare(NotifModel.iconSource("image://icon/foo?path=relative"), "")
    }

    function test_missing_names_are_not_invented() {
        compare(NotifModel.iconSource("image://icon/"), "")
        compare(NotifModel.iconSource("image://"), "")
    }

    function test_duplicates_match_app_title_and_body_exactly() {
        const first = { app: "whatsapp", title: "Víctor", body: "hola" }
        compare(NotifModel.isDuplicate(first, { app: "whatsapp", title: "Víctor", body: "hola" }), true)
        compare(NotifModel.isDuplicate(first, { app: "whatsapp", title: "Víctor", body: "otra" }), false)
        compare(NotifModel.isDuplicate(first, { app: "telegram", title: "Víctor", body: "hola" }), false)
        compare(NotifModel.isDuplicate(first, { app: "whatsapp", title: "Ana", body: "hola" }), false)
        compare(NotifModel.isDuplicate(null, first), false)
        compare(NotifModel.isDuplicate(first, null), false)
    }
}
