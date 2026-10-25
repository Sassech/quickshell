"""Tests for scripts/app-theme.py with a fake HOME (stdlib only).

Run from the repo root:
    python3 -I -m unittest discover -s scripts/tests -p 'test_*.py' -v
"""
import importlib.util
import io
import json
import os
import re
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True

_SCRIPT = Path(__file__).resolve().parent.parent / "app-theme.py"
_spec = importlib.util.spec_from_file_location("app_theme", _SCRIPT)
at = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(at)
REAL_SIGNAL_CAVA = getattr(at, "signal_cava", None)

PALETTE = {
    "_bg": "#24283B", "surface1": "#282D42", "surface2": "#2D3248",
    "surface3": "#31364F", "surface4": "#353B56", "overlay": "#3A405D",
    "muted3": "#323852", "muted2": "#414868", "muted1": "#C0CAF5",
    "text": "#A9B1D6", "accent": "#BB9AF7", "accentDim": "#7D5FB0",
    "accent2": "#B4F9F8", "error": "#F7768E", "warning": "#E0AF68",
    "yellow": "#E0AF68", "success": "#73DACA", "sky": "#7DCFFF",
    "blue": "#7AA2F7", "purple": "#9D7CD8",
}


class HomeCase(unittest.TestCase):
    """A fake HOME with ~/.config, and a palette.json written from PALETTE."""

    def setUp(self):
        # Never fall back to the real HOME: every path the script writes comes from these.
        self.addCleanup(mock.patch.stopall)
        self._tmp = tempfile.TemporaryDirectory()
        self.home = Path(self._tmp.name)
        self.cfg = self.home / ".config"
        self.cfg.mkdir()
        env = {"HOME": str(self.home), "XDG_CONFIG_HOME": str(self.cfg)}
        patcher = mock.patch.dict(os.environ, env)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.addCleanup(self._tmp.cleanup)
        self.pkill = mock.patch.object(at, "signal_cava", create=True).start()
        self.palette_path = self.home / "palette.json"
        self.write_palette(PALETTE)

    def write_palette(self, roles):
        self.palette_path.write_text(json.dumps(roles))

    def run_main(self, *argv):
        if os.environ.get("XDG_CONFIG_HOME") != str(self.cfg):
            raise AssertionError("refusing to run outside the fake HOME")
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = at.main(list(argv))
        return code, out.getvalue(), err.getvalue()

    def apply(self):
        return self.run_main("apply", str(self.palette_path))

    def snapshot(self):
        """Every file under HOME (except palette.json) with its bytes."""
        files = {}
        for p in sorted(self.home.rglob("*")):
            if p.is_file() and not p.is_symlink() and p != self.palette_path:
                files[str(p.relative_to(self.home))] = p.read_bytes()
        return files


class UsageTest(HomeCase):
    def test_usage_errors_exit_2(self):
        for argv in ([], ["apply"], ["bogus", "x"], ["apply", "a", "b"]):
            code, _, err = self.run_main(*argv)
            self.assertEqual(code, 2, argv)
            self.assertIn("Usage", err)
        self.assertEqual(self.snapshot(), {})

    def test_invalid_palette_writes_nothing(self):
        bad = dict(PALETTE)
        del bad["accent"]
        cases = ["not json", json.dumps(bad), json.dumps({**PALETTE, "text": "blue"}),
                 json.dumps([1, 2])]
        for raw in cases:
            self.palette_path.write_text(raw)
            code, _, err = self.apply()
            self.assertEqual(code, 1, raw)
            self.assertIn("palette", err.lower())
            self.assertEqual(self.snapshot(), {}, raw)

    def test_missing_palette_file(self):
        code, _, err = self.run_main("apply", str(self.home / "nope.json"))
        self.assertEqual(code, 1)
        self.assertEqual(self.snapshot(), {})

    def test_idempotent(self):
        (self.cfg / "gtk-4.0").mkdir()
        self.assertEqual(self.apply()[0], 0)
        first = self.snapshot()
        self.assertEqual(self.apply()[0], 0)
        self.assertEqual(self.snapshot(), first)


class Gtk4Test(HomeCase):
    def setUp(self):
        super().setUp()
        self.gtk = self.cfg / "gtk-4.0"
        self.gtk.mkdir()
        self.css = self.gtk / "gtk.css"
        self.base = self.home / ".themes/Flat/gtk-4.0/gtk.css"
        self.base.parent.mkdir(parents=True)
        self.base.write_text("@define-color accent_bg_color #2777ff;\n")

    def defines(self):
        out = {}
        for line in self.css.read_text().splitlines():
            if line.startswith("@define-color "):
                _, name, value = line.rstrip(";").split(None, 2)
                out[name] = value
        return out

    def test_symlinked_theme_is_imported_not_written_through(self):
        self.css.symlink_to(self.base)
        code, _, _ = self.apply()
        self.assertEqual(code, 0)
        self.assertFalse(self.css.is_symlink())
        self.assertEqual(self.base.read_text(), "@define-color accent_bg_color #2777ff;\n")
        text = self.css.read_text()
        self.assertTrue(text.startswith(at.GTK_MARK))
        self.assertIn(f'@import url("file://{self.base}");', text)
        # The import comes before our colors so ours win.
        self.assertLess(text.index("@import"), text.index("@define-color"))

    def test_libadwaita_named_colors(self):
        self.apply()
        d = self.defines()
        self.assertEqual(d["window_bg_color"], "#24283B")
        self.assertEqual(d["window_fg_color"], "#A9B1D6")
        self.assertEqual(d["view_bg_color"], "#282D42")
        self.assertEqual(d["headerbar_bg_color"], "#2D3248")
        self.assertEqual(d["card_bg_color"], "#2D3248")
        self.assertEqual(d["dialog_bg_color"], "#2D3248")
        self.assertEqual(d["popover_bg_color"], "#31364F")
        self.assertEqual(d["sidebar_bg_color"], "#282D42")
        self.assertEqual(d["accent_bg_color"], "#BB9AF7")
        self.assertEqual(d["accent_color"], "#BB9AF7")
        self.assertEqual(d["accent_fg_color"], "#24283B")
        self.assertEqual(d["destructive_bg_color"], "#F7768E")
        self.assertEqual(d["success_color"], "#73DACA")
        self.assertEqual(d["warning_color"], "#E0AF68")
        self.assertEqual(d["error_color"], "#F7768E")

    def test_no_previous_file_has_no_import(self):
        self.apply()
        self.assertNotIn("@import", self.css.read_text())

    def test_reapply_keeps_original_import(self):
        self.css.symlink_to(self.base)
        self.apply()
        self.write_palette({**PALETTE, "accent": "#112233"})
        self.apply()
        self.assertIn(f'file://{self.base}', self.css.read_text())
        self.assertEqual(self.defines()["accent_bg_color"], "#112233")

    def test_regular_file_is_kept_and_imported(self):
        self.css.write_text('/* mine */\n@import url("colors.css");\n')
        self.apply()
        # Same directory, so the user's relative imports still resolve.
        kept = self.gtk / "quickshell-base.css"
        self.assertEqual(kept.read_text(), '/* mine */\n@import url("colors.css");\n')
        self.assertIn(f'@import url("file://{kept}");', self.css.read_text())

    def test_new_user_theme_after_apply_becomes_the_base(self):
        self.css.symlink_to(self.base)
        self.apply()
        other = self.home / ".themes/Other/gtk.css"
        other.parent.mkdir(parents=True)
        other.write_text("")
        self.css.unlink()
        self.css.symlink_to(other)
        self.apply()
        text = self.css.read_text()
        self.assertIn(f'file://{other}', text)
        self.assertNotIn(f'file://{self.base}', text)

    def test_dangling_symlink_is_not_imported(self):
        self.css.symlink_to(self.home / "gone.css")
        self.assertEqual(self.apply()[0], 0)
        self.assertNotIn("@import", self.css.read_text())

    def test_without_gtk4_dir_it_is_created(self):
        self.css.parent.rmdir()
        self.assertEqual(self.apply()[0], 0)
        self.assertTrue(self.css.read_text().startswith(at.GTK_MARK))


CAVA_USER = """[general]
framerate = 60

[color]
gradient = 1
gradient_count = 8
gradient_color_1 = '#030508'

[smoothing]
noise_reduction = 77
"""


class CavaTest(HomeCase):
    def setUp(self):
        super().setUp()
        self.conf = self.cfg / "cava/config"
        self.conf.parent.mkdir()
        self.conf.write_text(CAVA_USER)

    def block(self):
        text = self.conf.read_text()
        return text[text.index(at.CAVA_BEGIN):]

    def test_block_is_appended_and_user_config_kept(self):
        self.assertEqual(self.apply()[0], 0)
        text = self.conf.read_text()
        self.assertTrue(text.startswith(CAVA_USER))
        block = self.block()
        self.assertTrue(block.rstrip().endswith(at.CAVA_END))
        self.assertIn("[color]", block)
        self.assertIn("gradient = 1", block)
        self.assertIn("gradient_count = 8", block)
        colors = re.findall(r"^gradient_color_(\d) = '(#[0-9A-F]{6})'$", block, re.M)
        self.assertEqual([n for n, _ in colors], [str(i) for i in range(1, 9)])
        self.assertEqual(colors[0][1], at.mix(PALETTE["_bg"], PALETTE["accent"], 0.4))
        self.assertEqual(colors[4][1], PALETTE["accent"])
        self.assertEqual(colors[7][1], PALETTE["accent2"])
        self.pkill.assert_called_once_with()

    def test_gradient_never_flat_when_accent_dim_equals_accent(self):
        # HyDE themes often map accentDim to the accent itself (Tokyo-Night does).
        self.write_palette({**PALETTE, "accentDim": PALETTE["accent"]})
        self.apply()
        colors = re.findall(r"^gradient_color_\d = '(#[0-9A-F]{6})'$", self.block(), re.M)
        self.assertEqual(len(set(colors)), 8)

    def test_reapply_replaces_the_block(self):
        self.apply()
        self.write_palette({**PALETTE, "accent2": "#010203"})
        self.apply()
        text = self.conf.read_text()
        self.assertEqual(text.count(at.CAVA_BEGIN), 1)
        self.assertEqual(text.count(at.CAVA_END), 1)
        self.assertIn("gradient_color_8 = '#010203'", text)
        self.assertTrue(text.startswith(CAVA_USER))

    def test_symlinked_config_is_edited_through_the_link(self):
        real = self.home / "dots/cava.conf"
        real.parent.mkdir()
        self.conf.rename(real)
        self.conf.symlink_to(real)
        self.apply()
        self.assertTrue(self.conf.is_symlink())
        self.assertIn(at.CAVA_BEGIN, real.read_text())

    def test_user_lines_after_the_block_are_kept(self):
        self.apply()
        with self.conf.open("a") as f:
            f.write("[eq]\n1 = 2\n")
        self.apply()
        text = self.conf.read_text()
        self.assertTrue(text.startswith(CAVA_USER))
        self.assertIn("[eq]\n1 = 2\n", text)
        self.assertEqual(text.count(at.CAVA_BEGIN), 1)

    def test_missing_pkill_does_not_fail_cava(self):
        # Call the real signal_cava (saved before the HomeCase stub) with pkill missing.
        with mock.patch.object(at, "signal_cava", REAL_SIGNAL_CAVA), \
                mock.patch.object(at.subprocess, "run", side_effect=FileNotFoundError("pkill")):
            code, _, err = self.apply()
        self.assertEqual(code, 0, err)
        self.assertIn(at.CAVA_BEGIN, self.conf.read_text())

    def test_file_mode_is_kept(self):
        self.conf.chmod(0o755)
        self.apply()
        self.assertEqual(self.conf.stat().st_mode & 0o777, 0o755)

    def test_without_cava_config_it_is_skipped(self):
        self.conf.unlink()
        self.assertEqual(self.apply()[0], 0)
        self.assertFalse(self.conf.exists())
        self.pkill.assert_not_called()

    def test_one_failing_app_does_not_stop_the_others(self):
        self.conf.unlink()
        self.conf.mkdir()
        code, _, err = self.apply()
        self.assertEqual(code, 1)
        self.assertIn("cava", err)
        self.assertTrue((self.cfg / "gtk-4.0/gtk.css").is_file())
        self.assertTrue((self.cfg / "btop/themes/quickshell.theme").is_file())


BTOP_CONF = """#* Name of a btop++/bpytop/bashtop formatted ".theme" file
color_theme = "Default"

#* If the theme set background should be shown
theme_background = true
"""


class BtopTest(HomeCase):
    def theme(self):
        text = (self.cfg / "btop/themes/quickshell.theme").read_text()
        return dict(re.findall(r'^theme\[(\w+)\]="(#[0-9A-F]{6})"$', text, re.M))

    def test_theme_file_is_written_without_btop(self):
        self.assertEqual(self.apply()[0], 0)
        t = self.theme()
        self.assertEqual(t["main_bg"], PALETTE["_bg"])
        self.assertEqual(t["main_fg"], PALETTE["text"])
        self.assertEqual(t["hi_fg"], PALETTE["accent"])
        self.assertEqual(t["selected_bg"], PALETTE["surface3"])
        self.assertEqual(t["inactive_fg"], PALETTE["muted2"])
        for key in ("cpu_start", "cpu_mid", "cpu_end", "temp_start", "used_end",
                    "download_start", "upload_end", "process_end", "div_line"):
            self.assertIn(key, t)
        self.assertFalse((self.cfg / "btop/btop.conf").exists())

    def test_btop_conf_selects_the_theme(self):
        conf = self.cfg / "btop/btop.conf"
        conf.parent.mkdir()
        conf.write_text(BTOP_CONF)
        self.apply()
        self.assertEqual(conf.read_text(),
                         BTOP_CONF.replace('color_theme = "Default"', 'color_theme = "quickshell"'))

    def test_btop_conf_without_the_key_gets_it(self):
        conf = self.cfg / "btop/btop.conf"
        conf.parent.mkdir()
        conf.write_text("theme_background = true\n")
        self.apply()
        self.assertEqual(conf.read_text(), 'theme_background = true\ncolor_theme = "quickshell"\n')


QT_CONF = """[Appearance]
color_scheme_path=/usr/share/qt5ct/colors/darker.conf
custom_palette=false
icon_theme=Papirus-Dark
style=Fusion

[Fonts]
fixed="Monospace,10,-1,5,50,0,0,0,0,0"
"""


class QtctTest(HomeCase):
    def scheme(self, tool):
        path = self.cfg / tool / "colors/quickshell.conf"
        rows = {}
        for line in path.read_text().splitlines():
            if "=" in line:
                key, value = line.split("=", 1)
                rows[key.strip()] = [c.strip() for c in value.split(",")]
        return rows

    def test_schemes_are_written_without_qtct(self):
        self.assertEqual(self.apply()[0], 0)
        for tool in ("qt5ct", "qt6ct"):
            text = (self.cfg / tool / "colors/quickshell.conf").read_text()
            self.assertTrue(text.startswith("[ColorScheme]\n"), tool)
            rows = self.scheme(tool)
            self.assertEqual(set(rows), {"active_colors", "disabled_colors", "inactive_colors"})
            for name, colors in rows.items():
                self.assertEqual(len(colors), 21, name)
                for c in colors:
                    self.assertRegex(c, r"^#[0-9A-F]{6}$")
            active = rows["active_colors"]
            self.assertEqual(active[0], PALETTE["text"])       # WindowText
            self.assertEqual(active[9], PALETTE["surface1"])   # Base
            self.assertEqual(active[10], PALETTE["_bg"])       # Window
            self.assertEqual(active[12], PALETTE["accent"])    # Highlight
            self.assertEqual(active[13], PALETTE["_bg"])       # HighlightedText
            self.assertEqual(rows["disabled_colors"][0], PALETTE["muted2"])
            self.assertFalse((self.cfg / tool / f"{tool}.conf").exists())

    def test_conf_points_at_the_scheme(self):
        conf = self.cfg / "qt5ct/qt5ct.conf"
        conf.parent.mkdir()
        conf.write_text(QT_CONF)
        self.apply()
        scheme = self.cfg / "qt5ct/colors/quickshell.conf"
        self.assertEqual(conf.read_text(), QT_CONF.replace(
            "color_scheme_path=/usr/share/qt5ct/colors/darker.conf", f"color_scheme_path={scheme}"
        ).replace("custom_palette=false", "custom_palette=true"))

    def test_conf_without_appearance_gets_the_section(self):
        conf = self.cfg / "qt6ct/qt6ct.conf"
        conf.parent.mkdir()
        conf.write_text("[Fonts]\nfixed=\"Mono,10\"\n")
        self.apply()
        scheme = self.cfg / "qt6ct/colors/quickshell.conf"
        self.assertEqual(conf.read_text(), "[Fonts]\nfixed=\"Mono,10\"\n\n[Appearance]\n"
                         f"color_scheme_path={scheme}\ncustom_palette=true\n")

    def test_appearance_missing_keys_are_added(self):
        conf = self.cfg / "qt6ct/qt6ct.conf"
        conf.parent.mkdir()
        conf.write_text("[Appearance]\nstyle=Fusion\n\n[Fonts]\nfixed=x\n")
        self.apply()
        scheme = self.cfg / "qt6ct/colors/quickshell.conf"
        self.assertEqual(conf.read_text(), "[Appearance]\nstyle=Fusion\n"
                         f"color_scheme_path={scheme}\ncustom_palette=true\n\n[Fonts]\nfixed=x\n")


class VscodeTest(HomeCase):
    def settings(self, product="Code"):
        path = self.cfg / product / "User/settings.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        return path

    def test_color_customizations_are_set_and_other_keys_kept(self):
        path = self.settings()
        path.write_text(json.dumps({"editor.fontSize": 14, "workbench.colorTheme": "One Dark"}, indent=4))
        self.assertEqual(self.apply()[0], 0)
        data = json.loads(path.read_text())
        self.assertEqual(data["editor.fontSize"], 14)
        self.assertEqual(data["workbench.colorTheme"], "One Dark")
        colors = data["workbench.colorCustomizations"]
        self.assertEqual(colors["editor.background"], PALETTE["_bg"])
        self.assertEqual(colors["editor.foreground"], PALETTE["text"])
        self.assertEqual(colors["activityBar.foreground"], PALETTE["accent"])
        self.assertEqual(colors["focusBorder"], PALETTE["accent"])
        self.assertEqual(colors["sideBar.background"], PALETTE["_bg"])
        self.assertEqual(colors["statusBar.background"], PALETTE["surface1"])
        for value in colors.values():
            self.assertRegex(value, r"^#[0-9A-F]{6}([0-9A-F]{2})?$")
        self.assertEqual(list(data), ["editor.fontSize", "workbench.colorTheme",
                                      "workbench.colorCustomizations"])
        self.assertTrue(path.read_text().startswith('{\n    "editor.fontSize"'))

    def test_previous_customizations_are_saved_once(self):
        path = self.settings()
        mine = {"editor.background": "#000000"}
        path.write_text(json.dumps({"workbench.colorCustomizations": mine}))
        self.apply()
        saved = self.cfg / "quickshell/config/app-theme/vscode-Code.orig.json"
        self.assertEqual(json.loads(saved.read_text()), {"workbench.colorCustomizations": mine})
        self.write_palette({**PALETTE, "_bg": "#101010"})
        self.apply()
        self.assertEqual(json.loads(saved.read_text()), {"workbench.colorCustomizations": mine})
        data = json.loads(path.read_text())
        self.assertEqual(data["workbench.colorCustomizations"]["editor.background"], "#101010")

    def test_user_only_customizations_are_kept_under_ours(self):
        path = self.settings()
        path.write_text(json.dumps({"workbench.colorCustomizations": {
            "editor.background": "#000000", "minimap.background": "#123456"}}))
        self.apply()
        self.apply()
        colors = json.loads(path.read_text())["workbench.colorCustomizations"]
        self.assertEqual(colors["minimap.background"], "#123456")
        self.assertEqual(colors["editor.background"], PALETTE["_bg"])

    def test_no_previous_customizations_are_saved_as_absent(self):
        path = self.settings()
        path.write_text("{}")
        self.apply()
        saved = self.cfg / "quickshell/config/app-theme/vscode-Code.orig.json"
        self.assertEqual(json.loads(saved.read_text()), {})

    def test_jsonc_settings_are_skipped_untouched(self):
        path = self.settings()
        raw = '{\n    // my font\n    "editor.fontSize": 14,\n}\n'
        path.write_text(raw)
        code, _, err = self.apply()
        self.assertEqual(code, 0)
        self.assertEqual(path.read_text(), raw)
        self.assertIn("settings.json", err)
        self.assertFalse((self.cfg / "quickshell/config/app-theme/vscode-Code.orig.json").exists())

    def test_every_installed_product_and_only_those(self):
        for product in ("VSCodium", "Code - OSS"):
            self.settings(product).write_text("{}")
        self.assertEqual(self.apply()[0], 0)
        for product in ("VSCodium", "Code - OSS"):
            data = json.loads((self.cfg / product / "User/settings.json").read_text())
            self.assertIn("workbench.colorCustomizations", data)
        self.assertFalse((self.cfg / "Code").exists())

    def test_tab_indented_settings_keep_tabs(self):
        path = self.settings()
        path.write_text('{\n\t"editor.fontSize": 14\n}\n')
        self.apply()
        self.assertTrue(path.read_text().startswith('{\n\t"editor.fontSize": 14,\n\t"workbench'))


if __name__ == "__main__":
    unittest.main()
