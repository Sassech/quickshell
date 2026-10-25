"""Tests for the HyDE palette source in scripts/parse-matugen.py (stdlib only).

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
from unittest import mock
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

sys.dont_write_bytecode = True

_SCRIPT = Path(__file__).resolve().parent.parent / "parse-matugen.py"
_spec = importlib.util.spec_from_file_location("parse_matugen", _SCRIPT)
pm = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pm)

# ── Fixtures: trimmed copies of the Catppuccin Mocha theme files ─────────────
KITTY = """$HOME/.config/kitty/theme.conf|killall -SIGUSR1 kitty

## name:     Catppuccin Mocha

# The basic colors
foreground              #CDD6F4
background              #1E1E2E
selection_background    #F5E0DC

# black
color0 #43465A
color8 #43465A
color1 #F38BA8
color2  #A6E3A1
color3  #F9E2AF
color4  #87B0F9
color5  #F5C2E7
color6  #94E2D5
color7  #CDD6F4
color15 #A1A8C9
"""

WAYBAR = """$HOME/.config/waybar/theme.css|${scrDir}/wbarconfgen.sh

/* To enable blur please make sure alpha is greater than 0 */
@define-color bar-bg rgba(0, 0, 0, 0.1);

@define-color main-bg #11111b;
@define-color main-fg #cdd6f4;

@define-color wb-act-bg #a6adc8;
@define-color wb-act-fg #313244;

@define-color wb-hvr-bg #f5c2e7;
"""

ROFI = """$HOME/.config/rofi/theme.rasi
* {
    main-bg:            #11111be6;
    main-fg:            #cdd6f4ff;
    main-br:            #cba6f7ff;
    main-ex:            #f5e0dcff;
    separatorcolor:     transparent;
}
"""

HYPR = """$HOME/.config/hypr/themes/theme.conf|> $HOME/.config/hypr/themes/colors.conf
$GTK_THEME=Catppuccin-Mocha

general {
    border_size = 2
    col.active_border = rgba(ca9ee6ff) rgba(f2d5cfff) 45deg
    col.inactive_border = rgba(b4befecc) rgba(6c7086cc) 45deg
}

decoration {
    rounding = 10
    dim_special = 0.3
}

group {
    col.border_active = rgba(111111ff) rgba(222222ff) 45deg
}
"""

FILES = {"kitty.theme": KITTY, "waybar.theme": WAYBAR, "rofi.theme": ROFI, "hypr.theme": HYPR}

# Every property the shell reads from Theme (names must never change).
THEME_PROPERTIES = [
    "_bg", "surface1", "surface2", "surface3", "surface4", "overlay",
    "muted3", "muted2", "muted1", "text", "accent", "accentDim", "accent2",
    "error", "warning", "yellow", "success", "sky", "blue", "purple",
    "dim", "cardBg", "cardBg2", "cardBg3", "scrim", "accentSurface",
    "successSurface", "hover", "hover2", "surfaceHover", "borderSubtle", "chipHover",
]

# Design-token properties; like the colors, their names must never change once used.
TOKEN_PROPERTIES = [
    "radiusSmall", "radius", "radiusLarge", "fontFamily",
    "fontSizeXs", "fontSizeSmall", "fontSize", "fontSizeMedium", "fontSizeLarge", "fontSizeXl",
    "spacingXs", "spacingSmall", "spacing", "spacingLarge",
]


def luminance(hex_color):
    h = hex_color.lstrip("#")
    return sum(int(h[i:i + 2], 16) for i in (0, 2, 4))


def contrast(a, b):
    """WCAG contrast ratio, computed independently of the script."""
    def lum(h):
        h = h.lstrip("#")
        chans = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        chans = [c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in chans]
        return 0.2126 * chans[0] + 0.7152 * chans[1] + 0.0722 * chans[2]
    hi, lo = sorted((lum(a), lum(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


class ThemeDirCase(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def write(self, files):
        for name, text in files.items():
            (self.dir / name).write_text(text)
        return str(self.dir)


class ParseColorTest(unittest.TestCase):
    def test_formats(self):
        cases = {
            "#abc": "#AABBCC",
            "#1e1e2e": "#1E1E2E",
            "#11111be6": "#11111B",
            "rgba(17, 17, 27, 0.9)": "#11111B",
            "rgb(255,0,16)": "#FF0010",
            "rgba(ca9ee6ff)": "#CA9EE6",
            "rgb(ca9ee6)": "#CA9EE6",
            "  #F5E0DC  ": "#F5E0DC",
        }
        for raw, want in cases.items():
            with self.subTest(raw=raw):
                self.assertEqual(pm.parse_color(raw), want)

    def test_invalid(self):
        for raw in ["transparent", "", "#12", "#GGGGGG", "rgba(1, 2)", "none"]:
            with self.subTest(raw=raw):
                self.assertIsNone(pm.parse_color(raw))


class HeaderTest(unittest.TestCase):
    def test_header_line_is_skipped(self):
        text = "foreground #FFFFFF|cmd\nbackground #000000\n"
        # A HyDE header always names a target path; data lines never do.
        header = "$HOME/.config/kitty/theme.conf|killall -SIGUSR1 kitty\nforeground #FFFFFF\n"
        self.assertEqual(pm.strip_header(header), "foreground #FFFFFF\n")
        self.assertEqual(pm.strip_header(text), text)

    def test_first_data_line_is_kept_without_header(self):
        self.assertEqual(pm.parse_rofi("* {\n  main-br: #cba6f7ff;\n}\n"), {"main-br": "#CBA6F7"})

    def test_header_does_not_leak_into_rofi(self):
        self.assertNotIn("$HOME/.config/rofi/theme.rasi", pm.strip_header(ROFI))


class FileParserTest(unittest.TestCase):
    def test_kitty_case_and_whitespace(self):
        got = pm.parse_kitty("x|y\nForeGround\t #cdd6f4\nCOLOR0    #43465a  # trailing\n# color1 #FFFFFF\n")
        self.assertEqual(got, {"foreground": "#CDD6F4", "color0": "#43465A"})

    def test_waybar(self):
        got = pm.parse_waybar(pm.strip_header(WAYBAR))
        self.assertEqual(got["main-bg"], "#11111B")
        self.assertEqual(got["wb-act-bg"], "#A6ADC8")
        self.assertEqual(got["bar-bg"], "#000000")

    def test_rofi_only_inside_star_block(self):
        got = pm.parse_rofi(pm.strip_header(ROFI) + "\nwindow {\n  main-br: #000000;\n}\n")
        self.assertEqual(got["main-br"], "#CBA6F7")
        self.assertEqual(got["main-bg"], "#11111B")
        self.assertNotIn("separatorcolor", got)

    def test_hypr_gradient(self):
        self.assertEqual(pm.parse_hypr_border(HYPR), ["#CA9EE6", "#F2D5CF"])

    def test_hypr_single_color(self):
        self.assertEqual(pm.parse_hypr_border("general {\n col.active_border = rgba(bb9af7ff)\n}\n"),
                         ["#BB9AF7"])

    def test_hypr_missing(self):
        self.assertEqual(pm.parse_hypr_border("general {\n}\n"), [])


class HyprRoundingTest(unittest.TestCase):
    def test_decoration_block(self):
        self.assertEqual(pm.parse_hypr_rounding(HYPR), 10)

    def test_inline_form(self):
        self.assertEqual(pm.parse_hypr_rounding("decoration:rounding = 3\n"), 3)

    def test_nested_groupbar_rounding_is_ignored(self):
        text = "group {\n groupbar {\n  rounding = 2\n }\n}\ndecoration {\n rounding = 12\n}\n"
        self.assertEqual(pm.parse_hypr_rounding(text), 12)

    def test_groupbar_only_has_no_radius(self):
        self.assertIsNone(pm.parse_hypr_rounding("group {\n groupbar {\n  rounding = 2\n }\n}\n"))

    def test_other_rounding_keys_are_ignored(self):
        self.assertIsNone(pm.parse_hypr_rounding("input {\n dots_rounding = -1\n}\n"))

    def test_missing(self):
        self.assertIsNone(pm.parse_hypr_rounding("general {\n}\n"))


class HydePaletteTest(ThemeDirCase):
    def test_full_mapping(self):
        roles = pm.hyde_palette(self.write(FILES)).roles
        want = {
            # muted2: color8 (#43465A) lifted toward text until it reads at 3:1.
            "_bg": "#11111B", "text": "#CDD6F4", "muted1": "#A1A8C9", "muted2": "#737890",
            "accent": "#CBA6F7", "accentDim": "#A6ADC8", "accent2": "#F2D5CF",
            "error": "#F38BA8", "success": "#A6E3A1", "yellow": "#F9E2AF", "warning": "#F9E2AF",
            "blue": "#87B0F9", "purple": "#F5C2E7", "sky": "#94E2D5",
            "surface1": "#171722",  # the island (_bg) with 3% of the text over it
        }
        for key, value in want.items():
            with self.subTest(role=key):
                self.assertEqual(roles[key], value)
        self.assertEqual(set(roles), set(pm.ROLE_NAMES))

    def test_surfaces_are_the_island_tone_lifted_toward_text(self):
        # Like a translucent layer over the island: same hue as _bg, never another tone.
        for files in (FILES, self.nordic()):
            roles = pm.hyde_palette(self.write(files)).roles
            steps = [roles[k] for k in ("surface1", "surface2", "surface3", "surface4", "overlay")]
            with self.subTest(bg=roles["_bg"]):
                self.assertEqual(len(set(steps)), len(steps))
                prev = 1.0
                for s in steps:
                    c = contrast(s, roles["_bg"])
                    self.assertGreater(c, prev)   # each step a little further from the island
                    self.assertLess(c, 1.6)       # but still reads as the island's tone
                    prev = c

    def test_muted3_is_dimmer_than_muted2(self):
        roles = pm.hyde_palette(self.write(FILES)).roles
        self.assertLess(luminance(roles["muted3"]), luminance(roles["muted2"]))
        self.assertGreater(luminance(roles["muted3"]), luminance(roles["_bg"]))

    def test_accent_falls_back_to_hypr_then_color4(self):
        files = dict(FILES)
        del files["rofi.theme"]
        self.assertEqual(pm.hyde_palette(self.write(files)).roles["accent"], "#CA9EE6")
        os.unlink(self.dir / "hypr.theme")
        roles = pm.hyde_palette(str(self.dir)).roles
        self.assertEqual(roles["accent"], "#87B0F9")
        self.assertEqual(roles["accent2"], roles["accent"])

    def test_accent2_falls_back_to_first_border_color(self):
        files = dict(FILES, **{"hypr.theme": "general {\n col.active_border = rgba(bb9af7ff)\n}\n"})
        self.assertEqual(pm.hyde_palette(self.write(files)).roles["accent2"], "#BB9AF7")

    def test_bg_falls_back_to_rofi_then_kitty(self):
        files = dict(FILES)
        del files["waybar.theme"]
        roles = pm.hyde_palette(self.write(files)).roles
        self.assertEqual(roles["_bg"], "#11111B")
        self.assertTrue(roles["accentDim"].startswith("#"))
        os.unlink(self.dir / "rofi.theme")
        self.assertEqual(pm.hyde_palette(str(self.dir)).roles["_bg"], "#1E1E2E")

    def nordic(self, rofi_br="#A6A6A6"):
        """Nordic-Blue shape: a mid-blue bar over a darker terminal background."""
        return {
            "kitty.theme": "x|y\nforeground #D8DEE9\nbackground #2E3440\ncolor0 #3B4252\n"
                           "color8 #4C566A\ncolor4 #81A1C1\ncolor15 #ECEFF4\n",
            "waybar.theme": "x|y\n@define-color main-bg #476A84;\n@define-color wb-act-bg #5A7D99;\n",
            "rofi.theme": "x|y\n* {\n    main-bg: #476A84E6;\n    main-br: " + rofi_br + "FF;\n}\n",
        }

    def test_mid_tone_bar_keeps_its_color(self):
        roles = pm.hyde_palette(self.write(self.nordic())).roles
        # The theme's own bar color stays the base (HyDE's Nordic-Blue bar is that blue).
        self.assertEqual(roles["_bg"], "#476A84")
        # Text still reads on every surface.
        for key in ("surface1", "surface2", "surface3", "surface4", "overlay"):
            with self.subTest(text_on=key):
                self.assertGreaterEqual(contrast(roles["text"], roles[key]), 4.5)

    def test_bar_bg_is_kept_when_surfaces_are_not_inverted(self):
        # Catppuccin-Mocha: the bar (#11111B) is already the darkest base.
        self.assertEqual(pm.hyde_palette(self.write(FILES)).roles["_bg"], "#11111B")

    def test_text_on_accent_stays_readable(self):
        # The shell draws _bg-colored text on accent (active workspace, buttons).
        for br in ("#A6A6A6", "#31748F", "#2E3440"):
            with self.subTest(accent=br):
                roles = pm.hyde_palette(self.write(self.nordic(br))).roles
                self.assertGreaterEqual(contrast(roles["accent"], roles["_bg"]), 4.5)

    def test_secondary_text_stays_readable_on_base_and_cards(self):
        for files in (self.nordic(), FILES):
            roles = pm.hyde_palette(self.write(files)).roles
            for bg in ("_bg", "overlay"):
                with self.subTest(theme=files["kitty.theme"][:30], bg=bg):
                    self.assertGreaterEqual(contrast(roles["text"], roles[bg]), 4.5)
                    self.assertGreaterEqual(contrast(roles["muted1"], roles[bg]), 4.5)
                    self.assertGreaterEqual(contrast(roles["muted2"], roles[bg]), 3.0)

    def test_readable_accent_is_kept_unchanged(self):
        self.assertEqual(pm.hyde_palette(self.write(FILES)).roles["accent"], "#CBA6F7")

    def test_light_theme_base_is_not_the_accent(self):
        # Catppuccin-Latte shape: light terminal, mid-grey bar equal to the rofi border.
        files = {
            "kitty.theme": "x|y\nforeground #4C4F69\nbackground #EFF1F5\ncolor0 #5C5F77\ncolor4 #1E66F5\n",
            "waybar.theme": "x|y\n@define-color main-bg #9CA0B0;\n",
            "rofi.theme": "x|y\n* {\n    main-bg: #9CA0B0E6;\n    main-br: #9CA0B0FF;\n}\n",
        }
        roles = pm.hyde_palette(self.write(files)).roles
        self.assertGreaterEqual(contrast(roles["accent"], roles["_bg"]), 4.5)
        self.assertGreaterEqual(contrast(roles["text"], roles["_bg"]), 4.5)

    def test_missing_kitty_keys_never_crash(self):
        files = dict(FILES, **{"kitty.theme": "x|y\nforeground #C0CAF5\ncolor7 #A9B1D6\n"})
        roles = pm.hyde_palette(self.write(files)).roles
        # muted1 falls back to color7 (#A9B1D6), lifted toward white only as far as it
        # needs to read on the cards: every channel is at least color7's.
        m1 = [int(roles["muted1"][i:i + 2], 16) for i in (1, 3, 5)]
        self.assertTrue(all(a >= b for a, b in zip(m1, (0xA9, 0xB1, 0xD6))), roles["muted1"])
        self.assertNotEqual(roles["muted1"], roles["text"])
        for key in pm.ROLE_NAMES:
            with self.subTest(role=key):
                self.assertRegex(roles[key], r"^#[0-9A-F]{6}$")

    def test_all_sources_missing_is_an_error(self):
        with self.assertRaises(pm.PaletteError):
            pm.hyde_palette(str(self.dir))

    def test_files_without_colors_count_as_missing(self):
        files = {name: "header|cmd\n# nothing here\n" for name in FILES}
        with self.assertRaises(pm.PaletteError):
            pm.hyde_palette(self.write(files))


class RenderTest(ThemeDirCase):
    def test_theme_qml_keeps_every_property(self):
        text = pm.render_theme(pm.hyde_palette(self.write(FILES)))
        for name in THEME_PROPERTIES:
            with self.subTest(prop=name):
                self.assertRegex(text, rf"readonly property color {name}:")
        self.assertIn('readonly property color accent:       "#CBA6F7"', text)
        self.assertTrue(text.startswith("pragma Singleton\n"))

    def test_hyprlock_is_not_rendered(self):
        self.assertFalse(hasattr(pm, "render_hyprlock"))


class TokenTest(ThemeDirCase):
    def tokens(self, files):
        return pm.render_theme(pm.hyde_palette(self.write(files)))

    def test_radius_comes_from_hypr_rounding(self):
        text = self.tokens(FILES)
        self.assertIn("readonly property int    radius:         10", text)
        self.assertIn("readonly property int    radiusSmall:    5", text)
        self.assertIn("readonly property int    radiusLarge:    14", text)

    def test_radius_defaults_without_rounding(self):
        files = dict(FILES, **{"hypr.theme": "general {\n col.active_border = rgba(bb9af7ff)\n}\n"})
        self.assertIn("readonly property int    radius:         8", self.tokens(files))

    def test_square_theme_keeps_every_radius_at_zero(self):
        files = dict(FILES, **{"hypr.theme": "decoration {\n rounding = 0\n}\n"})
        text = self.tokens(files)
        for name in ("radiusSmall", "radius", "radiusLarge"):
            with self.subTest(token=name):
                self.assertRegex(text, rf"readonly property int    {name}: +0\b")

    def test_every_token_is_rendered(self):
        text = self.tokens(FILES)
        for name in TOKEN_PROPERTIES:
            with self.subTest(token=name):
                self.assertRegex(text, rf"readonly property (int|string) +{name}:")
        self.assertIn('readonly property string fontFamily:     "JetBrainsMono Nerd Font"', text)

    def test_tertiary_text_reads_but_stays_dimmer(self):
        # muted3 colors inactive tabs, hints and placeholders, not only borders.
        for files in (FILES, HydePaletteTest.nordic(self)):
            roles = pm.hyde_palette(self.write(files)).roles
            for bg in ("_bg", "surface2"):
                with self.subTest(bg=bg, base=roles["_bg"]):
                    self.assertGreaterEqual(contrast(roles["muted3"], roles[bg]), 2.5)
                    self.assertLess(contrast(roles["muted3"], roles[bg]),
                                    contrast(roles["muted2"], roles[bg]))

    def test_matugen_tertiary_text_reads(self):
        rows = {
            "surface_dim": "#141318", "surface_container_low": "#1C1B20",
            "surface_container": "#201F24", "surface_container_high": "#2B292F",
            "surface_container_highest": "#36343A", "surface_bright": "#3A383E",
            "outline_variant": "#2A2830", "outline": "#938F99",
            "on_surface_variant": "#CAC4CF", "on_surface": "#E6E1E9",
            "primary": "#CDBDFF", "primary_container": "#4B3E76", "secondary": "#CBC3DC",
            "error": "#FFB4AB", "tertiary": "#EEB8CA",
        }
        table = "\n".join(f"│ {k} │ #000000 │  │ {v} │  │" for k, v in rows.items())
        fake = mock.Mock(stdout=table, stderr="")
        with mock.patch.object(pm.subprocess, "run", return_value=fake):
            roles = pm.matugen_palette("wall.png").roles
        self.assertGreaterEqual(contrast(roles["muted3"], roles["_bg"]), 2.5)
        self.assertGreaterEqual(contrast(roles["muted3"], roles["surface2"]), 2.5)
        self.assertEqual(roles["muted2"], "#938F99")

    def test_matugen_palette_gets_default_tokens(self):
        palette = pm.Palette(roles={n: "#000000" for n in pm.ROLE_NAMES}, source="Wallpaper: x",
                             headings=("a", "b"), notes={}, count=1)
        self.assertIn("readonly property int    radius:         8", pm.render_theme(palette))


class CliTest(ThemeDirCase):
    def run_main(self, argv):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = pm.main(argv)
        return code, out.getvalue(), err.getvalue()

    def test_hyde_theme_writes_theme_qml(self):
        theme_dir = self.write(FILES)
        out_dir = Path(tempfile.mkdtemp(dir=self._tmp.name))
        qml = out_dir / "Theme.qml"
        code, _, err = self.run_main(["--hyde-theme", theme_dir, str(qml)])
        self.assertEqual(code, 0, err)
        self.assertIn('"#11111B"', qml.read_text())

    def test_writes_palette_json_when_requested(self):
        theme_dir = self.write(FILES)
        out_dir = Path(tempfile.mkdtemp(dir=self._tmp.name))
        paths = [str(out_dir / n) for n in ("Theme.qml", "palette.json")]
        code, out, err = self.run_main(["--hyde-theme", theme_dir, *paths])
        self.assertEqual(code, 0, err)
        self.assertIn("palette.json written", out)
        self.assertEqual(sorted(p.name for p in out_dir.iterdir()), ["Theme.qml", "palette.json"])
        data = json.loads((out_dir / "palette.json").read_text())
        self.assertEqual(set(data), set(pm.ROLE_NAMES))
        self.assertEqual(data["accent"], "#CBA6F7")
        self.assertEqual(data["_bg"], "#11111B")
        self.assertFalse((out_dir / "palette.json.tmp").exists())

    def test_no_palette_json_by_default(self):
        theme_dir = self.write(FILES)
        out_dir = Path(tempfile.mkdtemp(dir=self._tmp.name))
        code, out, err = self.run_main(["--hyde-theme", theme_dir, str(out_dir / "Theme.qml")])
        self.assertEqual(code, 0, err)
        self.assertNotIn("palette.json", out)
        self.assertEqual(sorted(p.name for p in out_dir.iterdir()), ["Theme.qml"])

    def test_extra_arguments_are_a_usage_error(self):
        out_dir = Path(tempfile.mkdtemp(dir=self._tmp.name))
        code, _, err = self.run_main(["--hyde-theme", self.write(FILES), str(out_dir / "Theme.qml"),
                                      str(out_dir / "palette.json"), str(out_dir / "extra")])
        self.assertEqual(code, 1)
        self.assertIn("Usage", err)
        self.assertEqual(list(out_dir.iterdir()), [])

    def test_old_hyprlock_conf_argument_is_a_usage_error(self):
        out_dir = Path(tempfile.mkdtemp(dir=self._tmp.name))
        conf = out_dir / "hyprlock.conf"
        conf.write_text("previous")
        code, _, err = self.run_main(["--hyde-theme", self.write(FILES), str(out_dir / "Theme.qml"), str(conf)])
        self.assertEqual(code, 1)
        self.assertIn("Usage", err)
        self.assertEqual(conf.read_text(), "previous")
        self.assertEqual(sorted(p.name for p in out_dir.iterdir()), ["hyprlock.conf"])

    def test_all_missing_exits_nonzero_and_keeps_theme(self):
        empty = Path(tempfile.mkdtemp(dir=self._tmp.name))
        qml = self.dir / "Theme.qml"
        qml.write_text("previous")
        code, _, err = self.run_main(["--hyde-theme", str(empty), str(qml)])
        self.assertNotEqual(code, 0)
        self.assertIn("no palette", err.lower())
        self.assertEqual(qml.read_text(), "previous")
        self.assertFalse((self.dir / "Theme.qml.tmp").exists())

    def test_usage_errors(self):
        for argv in ([], ["only-one"], ["--hyde-theme"]):
            with self.subTest(argv=argv):
                code, _, err = self.run_main(argv)
                self.assertEqual(code, 1)
                self.assertIn("Usage", err)


if __name__ == "__main__":
    unittest.main()
