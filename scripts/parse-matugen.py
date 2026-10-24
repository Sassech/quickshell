#!/usr/bin/env python3
"""
Builds the shell palette and regenerates Components/Theme.qml, and optionally
hyprlock.conf and a palette JSON for the lockscreen, from it. Called by
wallpaper-set.sh and theme-set.sh.

Usage:
    parse-matugen.py <wallpaper> <output-theme.qml> [hyprlock.conf [palette.json]]
        Palette from matugen (Material You dark scheme of the wallpaper).
    parse-matugen.py --hyde-theme <theme-dir> <output-theme.qml> [hyprlock.conf [palette.json]]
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

USAGE = ("Usage: parse-matugen.py <wallpaper> <output-theme.qml> [hyprlock.conf [palette.json]]\n"
         "       parse-matugen.py --hyde-theme <theme-dir> <output-theme.qml> [hyprlock.conf [palette.json]]")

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
    black = _first(k("color0"), mix(term_bg, text, 0.25))
    muted2 = _first(k("color8"), k("color0"), mix(text, bg, 0.5))
    accent = _first(rofi.get("main-br"), border[0] if border else None, k("color4"), "#CDBDFF")

    roles = {
        "_bg":       bg,
        # Surfaces climb from the terminal background toward color0.
        "surface1":  mix(term_bg, black, 0.15),
        "surface2":  mix(term_bg, black, 0.30),
        "surface3":  mix(term_bg, black, 0.45),
        "surface4":  mix(term_bg, black, 0.60),
        "overlay":   mix(term_bg, black, 0.75),
        "muted3":    mix(muted2, bg, 0.5),
        "muted2":    muted2,
        "muted1":    _first(k("color15"), k("color7"), text),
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

    // ── Design tokens (radius, type, spacing) ─────────────────────────────
{render_tokens(palette.radius)}
}}
"""


def render_hyprlock(roles):
    def rgba(hex_color, alpha="FF"):
        h = hex_color.lstrip("#")
        return f"rgba({h}{alpha})"

    _base = roles["_bg"]
    _surf2 = roles["surface2"]
    _accent = roles["accent"]
    _success = roles["success"]
    _warning = roles["warning"]
    _error = roles["error"]
    _text = roles["text"]
    _muted1 = roles["muted1"]
    _muted2 = roles["muted2"]
    _yellow = roles["yellow"]

    return f"""# hyprlock.conf — auto-generated by wallpaper-set.sh
# Do not edit manually; re-run wallpaper-set.sh to update.

$font      = JetBrainsMono Nerd Font
$font_mono = JetBrainsMono Nerd Font

general {{
    hide_cursor        = true
    grace              = 0
    ignore_empty_input = false
}}

animations {{
    enabled = true
    bezier  = easeOut, 0.16, 1, 0.3, 1
    bezier  = easeIn,  0.7,  0, 0.84, 0
    animation = fadeIn,          1, 4, easeOut
    animation = fadeOut,         1, 4, easeIn
    animation = inputFieldDots,  1, 2, easeOut
    animation = inputFieldWidth, 1, 3, easeOut
    animation = inputFieldFade,  1, 3, easeOut
}}

# ── Background ────────────────────────────────────────────────────────────────
background {{
    monitor     =
    path        = screenshot
    blur_passes = 3
    blur_size   = 7
    brightness  = 0.65
    vibrancy    = 0.15
    contrast    = 0.85
}}

# ── Clock ─────────────────────────────────────────────────────────────────────
label {{
    monitor     =
    text        = $TIME
    font_size   = 88
    font_family = $font

    color         = {rgba(_text)}
    shadow_passes = 2
    shadow_size   = 6
    shadow_color  = {rgba(_base, 'CC')}

    position = 0, 200
    halign   = center
    valign   = center
}}

# ── Date ──────────────────────────────────────────────────────────────────────
label {{
    monitor     =
    text        = cmd[update:60000] date +"  %A, %d %B %Y"
    font_size   = 18
    font_family = $font

    color         = {rgba(_muted1, 'DD')}
    shadow_passes = 1
    shadow_size   = 4
    shadow_color  = {rgba(_base, 'CC')}

    position = 0, 120
    halign   = center
    valign   = center
}}

# ── Input field ───────────────────────────────────────────────────────────────
input-field {{
    monitor =
    size    = 340, 52

    outline_thickness = 2
    rounding          = 12

    inner_color = {rgba(_surf2, 'CC')}
    outer_color = {rgba(_accent, 'CC')}
    check_color = {rgba(_success)} {rgba(_accent)} 45deg
    fail_color  = {rgba(_error)} {rgba(_warning)} 40deg

    font_color    = {rgba(_text)}
    font_family   = $font_mono
    fade_on_empty = true
    fade_timeout  = 2000

    placeholder_text = <span foreground="#{_muted2}">  Contraseña</span>
    fail_text        = <span foreground="#{_error}">✗  $PAMFAIL</span>

    dots_spacing  = 0.35
    dots_center   = true
    dots_rounding = -1

    capslock_color = {rgba(_yellow)}

    position = 0, -20
    halign   = center
    valign   = center
}}

# ── Hint ──────────────────────────────────────────────────────────────────────
label {{
    monitor     =
    text        = ESC · Ctrl+U para limpiar
    font_size   = 11
    font_family = $font

    color    = {rgba(_muted2, '88')}
    position = 0, -90
    halign   = center
    valign   = center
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
    if not args or (hyde_dir is None and wallpaper is None):
        print(USAGE, file=sys.stderr)
        return 1
    output = args[0]
    hyprlock = args[1] if len(args) >= 2 else None
    palette_json = args[2] if len(args) >= 3 else None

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

    if hyprlock:
        if not write_atomic(hyprlock, render_hyprlock(palette.roles)):
            return 1
        print("hyprlock.conf written")

    # The lockscreen runs as its own config root and cannot import Theme, so it
    # reads the same roles from a JSON file inside that root.
    if palette_json:
        if not write_atomic(palette_json, json.dumps(palette.roles, indent=2) + "\n"):
            return 1
        print("palette.json written")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
