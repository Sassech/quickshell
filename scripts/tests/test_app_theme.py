"""Tests for scripts/app-theme.py with a fake HOME (stdlib only).

Run from the repo root:
    python3 -I -m unittest discover -s scripts/tests -p 'test_*.py' -v
"""
import importlib.util
import io
import json
import os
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
        self.addCleanup(mock.patch.stopall)
        self.palette_path = self.home / "palette.json"
        self.write_palette(PALETTE)

    def write_palette(self, roles):
        self.palette_path.write_text(json.dumps(roles))

    def run_main(self, *argv):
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
        self.css.write_text("/* mine */\n")
        self.apply()
        kept = self.cfg / "quickshell/config/app-theme/gtk4-base.css"
        self.assertEqual(kept.read_text(), "/* mine */\n")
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


if __name__ == "__main__":
    unittest.main()
