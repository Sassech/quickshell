import QtQuick
import QtTest
import "../../Components/locale-conf.js" as LocaleConf

// /etc/locale.conf parsing for the CC language panel (Modals/cc/CcLanguageController.qml).
// Run: bash scripts/tests/qml.test.sh
TestCase {
    name: "LocaleConf"

    function test_quoted_and_bare_values() {
        compare(LocaleConf.parseLang('LANG="es_MX.UTF-8"\n'), "es_MX.UTF-8")
        compare(LocaleConf.parseLang("LANG='en_US.UTF-8'\n"), "en_US.UTF-8")
        compare(LocaleConf.parseLang("LANG=C.UTF-8"), "C.UTF-8")
    }

    function test_only_lang_counts() {
        compare(LocaleConf.parseLang('# comment LANG=xx\nLC_TIME="en_GB.UTF-8"\n  LANG=de_DE.UTF-8  \n'), "de_DE.UTF-8")
        compare(LocaleConf.parseLang('LANGUAGE="es_MX:es"\nLANG=es_MX.UTF-8\n'), "es_MX.UTF-8")
    }

    function test_last_lang_wins() {
        compare(LocaleConf.parseLang('LANG=a\nLANG="b"\n'), "b")
    }

    function test_missing_lang_is_empty() {
        compare(LocaleConf.parseLang('LC_TIME="en_GB.UTF-8"\n'), "")
        compare(LocaleConf.parseLang("LANG=\n"), "")
        compare(LocaleConf.parseLang(""), "")
        compare(LocaleConf.parseLang(undefined), "")
    }
}
