#!/usr/bin/env python3
"""
Builds the shell palette and regenerates Components/Theme.qml, and optionally a
palette JSON for the native lockscreen, from it. Called by wallpaper-set.sh and
theme-set.sh.

Usage:
    parse-matugen.py <wallpaper> <output-theme.qml> [palette.json]
        Palette from matugen (Material You dark scheme of the wallpaper).
    parse-matugen.py --hyde-theme <theme-dir> <output-theme.qml> [palette.json]
        Palette from an installed HyDE theme (kitty/waybar/rofi/hypr .theme
        files, see docs/HYDE-PORT.md §3); no wallpaper is needed.

Both sources produce one role dict that the renderers below consume.
"""
import json
import os
import re
import subprocess
import sys
from collections import namedtuple

USAGE = ("Usage: parse-matugen.py <wallpaper> <output-theme.qml> [palette.json]\n"
         "       parse-matugen.py --hyde-theme <theme-dir> <output-theme.qml> [palette.json]")

# Order matches the rendered Theme.qml.
ROLE_NAMES = (
    "_bg", "surface1", "surface2", "surface3", "surface4", "overlay",
    "muted3", "muted2", "muted1", "text", "accent", "accentDim", "accent2",
    "error", "warning", "yellow", "success", "sky", "blue", "purple",
)

# Colors with no source of their own (matugen has no M3 equivalent).
FIXED = {
    "yellow":  "#F9D492",
    "success": "#8BD4A4",
    "sky":     "#88C9D4",
    "blue":    "#82AAFF",
    "purple":  "#C4B5FD",
}

# Design tokens. HyDE's bar takes its corner radius from Hyprland's
# decoration:rounding, so a theme's hypr.theme overrides DEFAULT_RADIUS.
DEFAULT_RADIUS = 8
FONT_FAMILY = "JetBrainsMono Nerd Font"
FONT_SIZES = (("fontSizeXs", 9), ("fontSizeSmall", 10), ("fontSize", 11),
              ("fontSizeMedium", 12), ("fontSizeLarge", 14), ("fontSizeXl", 18))
SPACINGS = (("spacingXs", 2), ("spacingSmall", 4), ("spacing", 8), ("spacingLarge", 12))

# roles: role → "#RRGGBB"; source: header comment; headings: the two section
# titles; notes: role → trailing comment; count: colors read from the source;
# radius: corner radius in px, or None for DEFAULT_RADIUS.
Palette = namedtuple("Palette", "roles source headings notes count radius", defaults=(None,))


class PaletteError(Exception):
    pass


# ── Colors ────────────────────────────────────────────────────────────────────
def parse_color(value):
    """Returns "#RRGGBB" (alpha dropped) or None for anything unrecognized."""
    v = value.strip().lower()
    m = re.fullmatch(r"#([0-9a-f]{3,8})", v)
    if m:
        h = m.group(1)
        if len(h) in (3, 4):
            return "#" + "".join(ch * 2 for ch in h[:3]).upper()
        if len(h) in (6, 8):
            return "#" + h[:6].upper()
        return None
    # Hyprland hex form: rgba(RRGGBBAA) / rgb(RRGGBB)
    m = re.fullmatch(r"rgba?\(\s*([0-9a-f]{6}|[0-9a-f]{8})\s*\)", v)
    if m:
        return "#" + m.group(1)[:6].upper()
    # Hyprland legacy form: 0xAARRGGBB
    m = re.fullmatch(r"0x([0-9a-f]{8})", v)
    if m:
        return "#" + m.group(1)[2:].upper()
    # CSS form: rgb(r, g, b) / rgba(r, g, b, a)
    m = re.fullmatch(r"rgba?\(([^)]*)\)", v)
    if m:
        parts = [p.strip() for p in m.group(1).split(",")]
        if len(parts) not in (3, 4):
            return None
        try:
            rgb = [max(0, min(255, round(float(p)))) for p in parts[:3]]
        except ValueError:
            return None
        return "#" + "".join(f"{c:02X}" for c in rgb)
    return None


def _rgb(hex_color):
    h = hex_color.lstrip("#")
    return [int(h[i:i + 2], 16) for i in (0, 2, 4)]


def mix(a, b, t):
    """Linear blend from a (t=0) to b (t=1)."""
    return "#" + "".join(f"{round(x + (y - x) * t):02X}" for x, y in zip(_rgb(a), _rgb(b)))


# ── HyDE theme files ──────────────────────────────────────────────────────────
def _luminance(hex_color):
    def lin(c):
        c /= 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = _rgb(hex_color)
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)


def contrast(a, b):
    """WCAG contrast ratio between two #RRGGBB colors (1.0 to 21.0)."""
    hi, lo = sorted((_luminance(a), _luminance(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def readable(color, backs, ratio, toward=None):
    """color, moved toward `toward` (default: white on dark backs, black on light ones)
    until it reaches `ratio` against every back. Already readable colors are kept."""
    if toward is None or contrast(toward, backs[0]) < ratio:
        toward = "#FFFFFF" if _luminance(backs[0]) < 0.18 else "#000000"
    for step in range(21):
        candidate = mix(color, toward, step / 20)
        if all(contrast(candidate, b) >= ratio for b in backs):
            return candidate
    return toward


def tertiary(color, muted2, backs):
    """muted3 colors inactive tabs, hints and placeholders as much as borders: lift it
    toward muted2 until it reads at 2.5:1, so it stays the dimmest text."""
    return readable(color, backs, 2.5, toward=muted2)


def strip_header(text):
    """Drops the HyDE `target|cmd` header, which always starts with a path."""
    first, _, rest = text.partition("\n")
    if re.match(r"\s*(\$\{?HOME\}?|~|/)\S*/", first):
        return rest
    return text


def parse_kitty(text):
    colors = {}
    for line in text.splitlines():
        parts = line.split()
        if len(parts) >= 2 and not parts[0].startswith("#"):
            color = parse_color(parts[1])
            if color:
                colors[parts[0].lower()] = color
    return colors


def parse_waybar(text):
    colors = {}
    for m in re.finditer(r"@define-color\s+([\w-]+)\s+([^;]+);", text):
        color = parse_color(m.group(2))
        if color:
            colors[m.group(1).lower()] = color
    return colors


def parse_rofi(text):
    """`name: value;` entries of the global `* { }` block only."""
    m = re.search(r"\*\s*\{([^}]*)\}", text)
    colors = {}
    if not m:
        return colors
    for name, value in re.findall(r"([\w-]+)\s*:\s*([^;]+);", m.group(1)):
        color = parse_color(value)
        if color:
            colors[name.lower()] = color
    return colors


def parse_hypr_border(text):
    """Colors of the first `col.active_border` (the `general` one), in order."""
    m = re.search(r"^\s*col\.active_border\s*=\s*(.+)$", text, re.MULTILINE)
    if not m:
        return []
    tokens = re.findall(r"rgba?\([^)]*\)|0x[0-9a-fA-F]{8}|#[0-9a-fA-F]{3,8}", m.group(1))
    return [c for c in map(parse_color, tokens) if c]


def parse_hypr_rounding(text):
    """`rounding` set directly in the decoration block, or `decoration:rounding`.

    Nested blocks have keys of the same name (group > groupbar), so the block
    path of each line is tracked instead of taking the first match.
    """
    blocks = []
    for raw in text.splitlines():
        line = raw.split("#", 1)[0].strip()
        if line.endswith("{"):
            blocks.append(line[:-1].strip())
            continue
        if line == "}":
            if blocks:
                blocks.pop()
            continue
        m = re.fullmatch(r"(?:(decoration):)?rounding\s*=\s*(\d+)", line)
        if m and (blocks == ["decoration"] or (not blocks and m.group(1))):
            return int(m.group(2))
    return None


def _read(theme_dir, name):
    try:
        with open(os.path.join(theme_dir, name), encoding="utf-8", errors="replace") as f:
            return strip_header(f.read())
    except OSError:
        return ""


def _first(*candidates):
    return next((c for c in candidates if c), None)


def hyde_palette(theme_dir):
    """Role mapping of docs/HYDE-PORT.md §3; every role has a fallback chain."""
    kitty = parse_kitty(_read(theme_dir, "kitty.theme"))
    waybar = parse_waybar(_read(theme_dir, "waybar.theme"))
    rofi = parse_rofi(_read(theme_dir, "rofi.theme"))
    hypr = _read(theme_dir, "hypr.theme")
    border = parse_hypr_border(hypr)
    count = len(kitty) + len(waybar) + len(rofi) + len(border)
    if not count:
        raise PaletteError(f"No palette found in HyDE theme {theme_dir} "
                           "(kitty/waybar/rofi/hypr .theme files missing or without colors)")

    k = kitty.get
    term_bg = _first(k("background"), waybar.get("main-bg"), rofi.get("main-bg"), "#141318")
    bg = _first(waybar.get("main-bg"), rofi.get("main-bg"), term_bg)
    text = _first(k("foreground"), waybar.get("main-fg"), rofi.get("main-fg"), "#E6E1E9")
    # Surfaces are the island color (_bg) with a little of the text over it, like a
    # translucent layer: cards and chips keep the island's tone instead of bringing
    # the terminal background's (HyDE draws its modules on the bar color itself). The
    # last step stays small enough for text to read on a mid-tone bar (Nordic-Blue).
    surfaces = [mix(bg, text, t) for t in (0.03, 0.06, 0.09, 0.12, 0.14)]
    # Text roles are checked against the base and the lightest card they sit on.
    backs = (bg, surfaces[-1])
    text = readable(text, backs, 4.5)
    muted2 = readable(_first(k("color8"), k("color0"), mix(text, bg, 0.5)), backs, 3.0, toward=text)
    muted1 = readable(_first(k("color15"), k("color7"), text), backs, 4.5)
    accent_candidates = [c for c in (rofi.get("main-br"), border[0] if border else None,
                                     k("color4")) if c]
    accent = next((c for c in accent_candidates if contrast(c, bg) >= 4.5), None)
    if accent is None:
        accent = readable(_first(*accent_candidates, "#CDBDFF"), (bg,), 4.5)

    roles = {
        "_bg":       bg,
        "surface1":  surfaces[0],
        "surface2":  surfaces[1],
        "surface3":  surfaces[2],
        "surface4":  surfaces[3],
        "overlay":   surfaces[4],
        "muted3":    tertiary(mix(muted2, bg, 0.5), muted2, (bg, surfaces[1])),
        "muted2":    muted2,
        "muted1":    muted1,
        "text":      text,
        "accent":    accent,
        "accentDim": _first(waybar.get("wb-act-bg"), mix(accent, bg, 0.6)),
        "accent2":   _first(border[1] if len(border) > 1 else None,
                            border[0] if border else None, accent),
        "error":     _first(k("color1"), "#FFB4AB"),
        "warning":   _first(k("color3"), FIXED["yellow"]),
        "yellow":    _first(k("color3"), FIXED["yellow"]),
        "success":   _first(k("color2"), FIXED["success"]),
        "sky":       _first(k("color6"), FIXED["sky"]),
        "blue":      _first(k("color4"), FIXED["blue"]),
        "purple":    _first(k("color5"), FIXED["purple"]),
    }
    return Palette(
        roles=roles,
        source=f"HyDE theme: {os.path.basename(os.path.normpath(theme_dir))}",
        headings=("── HyDE theme palette ─────────────────────────────────────────────",
                  "── Semantic (theme terminal colors) ──────────────────────────────"),
        notes={"_bg": "base color — internal use only"},
        count=count,
        radius=parse_hypr_rounding(hypr),
    )


# ── matugen ───────────────────────────────────────────────────────────────────
def matugen_palette(wallpaper):
    try:
        result = subprocess.run(
            ["matugen", "-m", "dark", "image", wallpaper,
             "--prefer", "saturation", "--dry-run", "--show-colors"],
            capture_output=True, text=True,
            timeout=30,  # evita que matugen cuelgue indefinidamente
        )
    except subprocess.TimeoutExpired:
        raise PaletteError("matugen tardó más de 30s, abortando.")

    raw = result.stdout + result.stderr

    # Parse the unicode box-drawing table: each row looks like
    #   │ name              │ #LIGHT │  │ #DARK  │  │
    colors = {}
    for line in raw.split("\n"):
        parts = line.split("│")
        if len(parts) >= 5:
            name = parts[1].strip()
            dark = parts[4].strip()
            dark = dark.split()[0] if dark else ""
            if re.match(r"^#[0-9A-Fa-f]{6}$", dark) and name:
                colors[name] = dark.upper()

    if not colors:
        raise PaletteError("No colors parsed from matugen output.\nRaw output: " + raw[:400])

    def c(key, fallback):
        return colors.get(key, fallback)

    roles = {
        "_bg":       c('surface_dim',               '#141318'),
        "surface1":  c('surface_container_low',     '#1C1B20'),
        "surface2":  c('surface_container',         '#201F24'),
        "surface3":  c('surface_container_high',    '#2B292F'),
        "surface4":  c('surface_container_highest', '#36343A'),
        "overlay":   c('surface_bright',            '#3A383E'),
        "muted3":    c('outline_variant',           '#48454E'),
        "muted2":    c('outline',                   '#938F99'),
        "muted1":    c('on_surface_variant',        '#CAC4CF'),
        "text":      c('on_surface',                '#E6E1E9'),
        "accent":    c('primary',                   '#CDBDFF'),
        "accentDim": c('primary_container',         '#4B3E76'),
        "accent2":   c('secondary',                 '#CBC3DC'),
        "error":     c('error',                     '#FFB4AB'),
        "warning":   c('tertiary',                  '#EEB8CA'),
        **FIXED,
    }
    roles["muted3"] = tertiary(roles["muted3"], roles["muted2"], (roles["_bg"], roles["surface2"]))
    notes = {"_bg": "base color — internal use only"}
    notes.update({k: "no M3 equivalent — fixed" for k in FIXED})
    notes["blue"] += " (PowerSaver)"
    notes["purple"] += " (Log out)"
    return Palette(
        roles=roles,
        source=f"Wallpaper: {wallpaper}",
        headings=("── Wallpaper-derived (Material You dark scheme) ──────────────────────",
                  "── Semantic (also wallpaper-aware) ───────────────────────────────────"),
        notes=notes,
        count=len(colors),
    )


# ── Renderers ─────────────────────────────────────────────────────────────────
def _role_line(palette, name):
    line = f'    readonly property color {name + ":":<14}"{palette.roles[name]}"'
    note = palette.notes.get(name)
    return f"{line}   // {note}" if note else line


def _token_line(kind, name, value, note=None):
    line = f"    readonly property {kind:<6} {name + ':':<15} {value}"
    return f"{line}   // {note}" if note else line


def render_tokens(radius):
    radius = DEFAULT_RADIUS if radius is None else radius
    # Small/large keep the HyDE look (half the corner for chips, a bit more for
    # cards); a square theme (rounding 0) stays square everywhere.
    lines = [
        _token_line("int", "radiusSmall", radius // 2),
        _token_line("int", "radius", radius, "Hyprland decoration:rounding"),
        _token_line("int", "radiusLarge", radius + 4 if radius else 0),
        _token_line("string", "fontFamily", f'"{FONT_FAMILY}"'),
    ]
    lines += [_token_line("int", n, v) for n, v in FONT_SIZES + SPACINGS]
    return "\n".join(lines)


def render_theme(palette):
    main = "\n".join(_role_line(palette, n) for n in ROLE_NAMES[:13])
    semantic = "\n".join(_role_line(palette, n) for n in ROLE_NAMES[13:])
    return f"""pragma Singleton
import QtQuick

// ─────────────────────────────────────────────────────────────────────────────
// Theme — auto-generated by wallpaper-set.sh
// {palette.source}
// Re-run  ~/.config/quickshell/scripts/wallpaper-set.sh  to update.
// ─────────────────────────────────────────────────────────────────────────────
QtObject {{

    // {palette.headings[0]}
{main}

    // {palette.headings[1]}
{semantic}

    // ── Computed alpha variants (auto-update from above) ──────────────────
    readonly property color dim:            Qt.rgba(_bg.r, _bg.g, _bg.b, 0.80)
    readonly property color cardBg:         Qt.rgba(_bg.r, _bg.g, _bg.b, 0.91)
    readonly property color cardBg2:        Qt.rgba(_bg.r, _bg.g, _bg.b, 0.60)
    readonly property color cardBg3:        Qt.rgba(_bg.r, _bg.g, _bg.b, 0.97)
    readonly property color scrim:          Qt.rgba(0, 0, 0, 0.55)
    readonly property color accentSurface:  Qt.tint(surface2, Qt.rgba(accent.r,  accent.g,  accent.b,  0.22))
    readonly property color successSurface: Qt.tint(surface2, Qt.rgba(success.r, success.g, success.b, 0.22))
    readonly property color hover:          Qt.rgba(1, 1, 1, 0.08)
    readonly property color hover2:         Qt.rgba(1, 1, 1, 0.20)
    readonly property color surfaceHover:   Qt.rgba(1, 1, 1, 0.08)   // alias for hover — used by TrayIcon hover state
    readonly property color borderSubtle:   Qt.rgba(1, 1, 1, 0.12)   // subtle border — used by TrayIcon tooltip
    readonly property color chipHover:      Qt.rgba(text.r, text.g, text.b, 0.10)   // bar module hover; modules are transparent on their island (HyDE)

    // ── Design tokens (radius, type, spacing) ─────────────────────────────
{render_tokens(palette.radius)}
}}
"""


def write_atomic(path, content):
    """Write atómico: escribir a .tmp y mover — el destino nunca queda corrupto."""
    tmp = path + ".tmp"
    try:
        with open(tmp, "w") as f:
            f.write(content)
        os.replace(tmp, path)  # atómico en POSIX
    except Exception as e:
        # Limpiar .tmp si quedó
        try:
            os.unlink(tmp)
        except OSError:
            pass
        print(f"ERROR: No se pudo escribir {path}: {e}", file=sys.stderr)
        return False
    return True


def main(argv):
    args = list(argv)
    hyde_dir = wallpaper = None
    if args[:1] == ["--hyde-theme"]:
        hyde_dir, args = (args[1] if len(args) > 1 else None), args[2:]
    elif args:
        wallpaper, args = args[0], args[1:]
    # The optional path used to be hyprlock.conf: requiring .json keeps a stale
    # caller from overwriting that file with palette JSON.
    if (not args or len(args) > 2 or (hyde_dir is None and wallpaper is None)
            or (len(args) == 2 and not args[1].endswith(".json"))):
        print(USAGE, file=sys.stderr)
        return 1
    output = args[0]
    palette_json = args[1] if len(args) == 2 else None

    try:
        palette = hyde_palette(hyde_dir) if hyde_dir is not None else matugen_palette(wallpaper)
    except PaletteError as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return 1

    # The palette is complete before anything is written: a bad source never
    # touches the existing Theme.qml.
    if not write_atomic(output, render_theme(palette)):
        return 1
    print(f"Theme.qml written ({palette.count} colors extracted)")

    # The lockscreen runs as its own config root and cannot import Theme, so it
    # reads the same roles from a JSON file inside that root.
    if palette_json:
        if not write_atomic(palette_json, json.dumps(palette.roles, indent=2) + "\n"):
            return 1
        print("palette.json written")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
