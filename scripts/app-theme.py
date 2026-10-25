#!/usr/bin/env python3
"""
Carries the active shell palette to apps outside Quickshell, the way HyDE's
"always" wallbash templates do: the same colors whether the palette came from
the wallpaper (matugen) or from a HyDE theme. Called by wallpaper-set.sh after
every palette regeneration.

Usage:
    app-theme.py apply <palette.json>
        <palette.json> is the role dict written by parse-matugen.py
        (lockscreen/palette.json). Exit 2 = usage error, 1 = invalid palette
        (nothing is written) or an app that could not be themed (the others
        are still themed).

Targets:
    gtk4    ~/.config/gtk-4.0/gtk.css with libadwaita's named colors. A previous
            gtk.css that is not ours (e.g. a symlink set by nwg-look) is
            imported first, so its theme stays underneath ours.
    cava    A marked [color] gradient block at the end of ~/.config/cava/config
            (skipped when cava never ran), then SIGUSR2 to reload it live.
    btop    ~/.config/btop/themes/quickshell.theme, selected in btop.conf when
            that file exists.
    qtct    ~/.config/qt{5,6}ct/colors/quickshell.conf, selected (custom
            palette) in qt5ct.conf/qt6ct.conf when that file exists.
    vscode  workbench.colorCustomizations in each existing Code, VSCodium and
            Code - OSS settings.json (live, over any color theme). The previous
            value is saved once under config/app-theme/; a settings.json with
            comments is skipped with a warning, never rewritten.
"""
import json
import os
import re
import shutil
import subprocess
import sys

USAGE = "Usage: app-theme.py apply <palette.json>"

# Same roles as parse-matugen.py's ROLE_NAMES.
ROLE_NAMES = (
    "_bg", "surface1", "surface2", "surface3", "surface4", "overlay",
    "muted3", "muted2", "muted1", "text", "accent", "accentDim", "accent2",
    "error", "warning", "yellow", "success", "sky", "blue", "purple",
)
HEX_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")

GTK_MARK = "/* quickshell app theme (managed by app-theme.py) */"
CAVA_BEGIN = "### quickshell colors (managed by app-theme.py) ###"
CAVA_END = "### end quickshell colors ###"


class PaletteError(Exception):
    pass


def config_dir():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")


def state_dir():
    return os.path.join(config_dir(), "quickshell", "config", "app-theme")


def warn(msg):
    print(f"⚠️  {msg}", file=sys.stderr)


def load_palette(path):
    try:
        with open(path) as f:
            roles = json.load(f)
    except (OSError, ValueError) as e:
        raise PaletteError(f"cannot read palette {path}: {e}")
    if not isinstance(roles, dict):
        raise PaletteError(f"palette {path} is not an object")
    for name in ROLE_NAMES:
        value = roles.get(name)
        if not isinstance(value, str) or not HEX_RE.match(value):
            raise PaletteError(f"palette {path}: role {name} is missing or not #RRGGBB")
    return {name: roles[name].upper() for name in ROLE_NAMES}


def write_atomic(path, content):
    """Writes through a temp file; replacing a symlink replaces the link, not its target."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".qs-tmp"
    try:
        with open(tmp, "w") as f:
            f.write(content)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def edit_in_place(path, content):
    """For the user's own config files: a symlinked one (e.g. into a dotfiles repo) stays a link,
    and the file keeps its permissions."""
    real = os.path.realpath(path)
    mode = os.stat(real).st_mode & 0o7777
    write_atomic(real, content)
    os.chmod(real, mode)


def read_text(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return None


# ── GTK4 / libadwaita ────────────────────────────────────────────────────────
def gtk4_colors(p):
    return (
        ("window_bg_color", p["_bg"]), ("window_fg_color", p["text"]),
        ("view_bg_color", p["surface1"]), ("view_fg_color", p["text"]),
        ("headerbar_bg_color", p["surface2"]), ("headerbar_fg_color", p["text"]),
        ("headerbar_backdrop_color", p["_bg"]),
        ("sidebar_bg_color", p["surface1"]), ("sidebar_fg_color", p["text"]),
        ("sidebar_backdrop_color", p["_bg"]),
        ("card_bg_color", p["surface2"]), ("card_fg_color", p["text"]),
        ("dialog_bg_color", p["surface2"]), ("dialog_fg_color", p["text"]),
        ("popover_bg_color", p["surface3"]), ("popover_fg_color", p["text"]),
        ("accent_bg_color", p["accent"]), ("accent_fg_color", p["_bg"]),
        ("accent_color", p["accent"]),
        ("destructive_bg_color", p["error"]), ("destructive_fg_color", p["_bg"]),
        ("destructive_color", p["error"]),
        ("success_bg_color", p["success"]), ("success_fg_color", p["_bg"]),
        ("success_color", p["success"]),
        ("warning_bg_color", p["warning"]), ("warning_fg_color", p["_bg"]),
        ("warning_color", p["warning"]),
        ("error_bg_color", p["error"]), ("error_fg_color", p["_bg"]),
        ("error_color", p["error"]),
    )


def gtk4_base(css):
    """The stylesheet ours imports: the user's own one, recorded the first time it is replaced."""
    record = os.path.join(state_dir(), "gtk4.base")
    if os.path.islink(css) or (os.path.isfile(css) and not (read_text(css) or "").startswith(GTK_MARK)):
        if os.path.islink(css):
            base = os.path.realpath(css)
        else:
            # Kept next to gtk.css so its own relative @imports still resolve.
            base = os.path.join(os.path.dirname(css), "quickshell-base.css")
            shutil.copyfile(css, base)
        write_atomic(record, base + "\n")
    base = (read_text(record) or "").strip()
    return base if base and os.path.isfile(base) else None


def apply_gtk4(p):
    css = os.path.join(config_dir(), "gtk-4.0", "gtk.css")
    base = gtk4_base(css)
    lines = [GTK_MARK]
    if base:
        lines.append(f'@import url("file://{base}");')
    lines += [f"@define-color {name} {value};" for name, value in gtk4_colors(p)]
    write_atomic(css, "\n".join(lines) + "\n")
    return "gtk4"


# ── cava ─────────────────────────────────────────────────────────────────────
def _rgb(hex_color):
    h = hex_color.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(a, b, t):
    """Color t of the way from a to b."""
    return "#" + "".join(f"{round(x + (y - x) * t):02X}" for x, y in zip(_rgb(a), _rgb(b)))


def cava_gradient(p):
    """8 colors bottom to top: background-tinted accent → accent, then accent → accent2.
    Not from accentDim: HyDE themes often set it to the accent itself."""
    low = [mix(p["_bg"], p["accent"], 0.4 + 0.15 * i) for i in range(4)]
    high = [mix(p["accent"], p["accent2"], i / 3) for i in range(4)]
    return low + high


def signal_cava():
    """SIGUSR2 makes a running cava reload its colors."""
    try:
        subprocess.run(["pkill", "-USR2", "-x", "cava"], capture_output=True, check=False)
    except OSError:
        pass  # no pkill: cava picks the colors up on its next start


def apply_cava(p):
    conf = os.path.join(config_dir(), "cava", "config")
    text = read_text(conf)
    if text is None:
        if os.path.exists(conf):
            raise OSError(f"cannot read {conf}")
        return None  # cava never ran: nothing to theme
    # A later [color] section overrides the user's keys; the user's own stays above.
    # Only our block is dropped; anything the user wrote after it stays.
    if CAVA_BEGIN in text:
        start = text.index(CAVA_BEGIN)
        end = text.find(CAVA_END, start)
        rest = text[end + len(CAVA_END):].lstrip("\n") if end != -1 else ""
        text = text[:start] + rest
    block = [CAVA_BEGIN, "[color]", "gradient = 1", "gradient_count = 8"]
    block += [f"gradient_color_{i} = '{c}'" for i, c in enumerate(cava_gradient(p), 1)]
    block.append(CAVA_END)
    if text and not text.endswith("\n"):
        text += "\n"
    edit_in_place(conf, text + "\n".join(block) + "\n")
    signal_cava()
    return "cava"


# ── btop ─────────────────────────────────────────────────────────────────────
def btop_theme(p):
    return (
        ("main_bg", p["_bg"]), ("main_fg", p["text"]), ("title", p["text"]),
        ("hi_fg", p["accent"]), ("selected_bg", p["surface3"]), ("selected_fg", p["accent"]),
        ("inactive_fg", p["muted2"]), ("graph_text", p["muted1"]), ("meter_bg", p["surface3"]),
        ("proc_misc", p["accent2"]), ("cpu_box", p["muted3"]), ("mem_box", p["muted3"]),
        ("net_box", p["muted3"]), ("proc_box", p["muted3"]), ("div_line", p["muted3"]),
        ("temp_start", p["success"]), ("temp_mid", p["warning"]), ("temp_end", p["error"]),
        ("cpu_start", p["accent2"]), ("cpu_mid", p["accent"]), ("cpu_end", p["error"]),
        ("free_start", p["success"]), ("free_mid", p["success"]), ("free_end", p["accent2"]),
        ("cached_start", p["blue"]), ("cached_mid", p["blue"]), ("cached_end", p["sky"]),
        ("available_start", p["yellow"]), ("available_mid", p["yellow"]), ("available_end", p["warning"]),
        ("used_start", p["purple"]), ("used_mid", p["accent"]), ("used_end", p["error"]),
        ("download_start", p["accentDim"]), ("download_mid", p["accent"]), ("download_end", p["accent2"]),
        ("upload_start", p["accentDim"]), ("upload_mid", p["purple"]), ("upload_end", p["accent"]),
        ("process_start", p["accent2"]), ("process_mid", p["accent"]), ("process_end", p["error"]),
    )


BTOP_THEME_RE = re.compile(r"^[ \t]*color_theme[ \t]*=.*$", re.M)


def apply_btop(p):
    base = os.path.join(config_dir(), "btop")
    lines = ["# quickshell theme (managed by app-theme.py)"]
    lines += [f'theme[{key}]="{value}"' for key, value in btop_theme(p)]
    write_atomic(os.path.join(base, "themes", "quickshell.theme"), "\n".join(lines) + "\n")
    conf = os.path.join(base, "btop.conf")
    text = read_text(conf)
    if text is not None:
        wanted = 'color_theme = "quickshell"'
        if BTOP_THEME_RE.search(text):
            new = BTOP_THEME_RE.sub(wanted, text, count=1)
        else:
            new = text + ("" if not text or text.endswith("\n") else "\n") + wanted + "\n"
        if new != text:
            edit_in_place(conf, new)
    return "btop"


# ── qt5ct / qt6ct ────────────────────────────────────────────────────────────
# QPalette::ColorRole order, as qt5ct/qt6ct read it.
QT_ROLES = (
    "WindowText", "Button", "Light", "Midlight", "Dark", "Mid", "Text", "BrightText",
    "ButtonText", "Base", "Window", "Shadow", "Highlight", "HighlightedText", "Link",
    "LinkVisited", "AlternateBase", "NoRole", "ToolTipBase", "ToolTipText", "PlaceholderText",
)


def qt_scheme(p):
    active = {
        "WindowText": p["text"], "Button": p["surface2"], "Light": p["surface4"],
        "Midlight": p["surface3"], "Dark": p["_bg"], "Mid": p["surface1"], "Text": p["text"],
        "BrightText": p["text"], "ButtonText": p["text"], "Base": p["surface1"],
        "Window": p["_bg"], "Shadow": p["_bg"], "Highlight": p["accent"],
        "HighlightedText": p["_bg"], "Link": p["accent"], "LinkVisited": p["purple"],
        "AlternateBase": p["surface2"], "NoRole": p["_bg"], "ToolTipBase": p["surface3"],
        "ToolTipText": p["text"], "PlaceholderText": p["muted2"],
    }
    disabled = {**active, "WindowText": p["muted2"], "Text": p["muted2"],
                "ButtonText": p["muted2"], "Highlight": p["surface4"], "HighlightedText": p["muted2"]}
    inactive = {**active, "Highlight": p["accentDim"], "HighlightedText": p["text"]}

    def row(colors):
        return ", ".join(colors[role] for role in QT_ROLES)

    return ("[ColorScheme]\n"
            f"active_colors={row(active)}\n"
            f"disabled_colors={row(disabled)}\n"
            f"inactive_colors={row(inactive)}\n")


def set_ini_keys(text, section, values):
    """Sets key=value pairs in one [section] of a Qt-style INI, keeping every other line."""
    lines = text.splitlines()
    header = f"[{section}]"
    start = next((i for i, line in enumerate(lines) if line.strip() == header), None)
    if start is None:
        if lines and lines[-1].strip():
            lines.append("")
        lines.append(header)
        lines += [f"{k}={v}" for k, v in values]
        return "\n".join(lines) + "\n"
    end = next((i for i in range(start + 1, len(lines)) if lines[i].lstrip().startswith("[")), len(lines))
    missing = []
    for key, value in values:
        for i in range(start + 1, end):
            if lines[i].split("=", 1)[0].strip() == key and "=" in lines[i]:
                lines[i] = f"{key}={value}"
                break
        else:
            missing.append(f"{key}={value}")
    last = max((i for i in range(start, end) if lines[i].strip()), default=start)
    lines[last + 1:last + 1] = missing
    return "\n".join(lines) + "\n"


def apply_qtct(p):
    scheme = qt_scheme(p)
    for tool in ("qt5ct", "qt6ct"):
        base = os.path.join(config_dir(), tool)
        path = os.path.join(base, "colors", "quickshell.conf")
        write_atomic(path, scheme)
        conf = os.path.join(base, f"{tool}.conf")
        text = read_text(conf)
        if text is not None:
            new = set_ini_keys(text, "Appearance",
                               (("color_scheme_path", path), ("custom_palette", "true")))
            if new != text:
                edit_in_place(conf, new)
    return "qt5ct/qt6ct"


# ── VSCode ───────────────────────────────────────────────────────────────────
VSCODE_PRODUCTS = ("Code", "VSCodium", "Code - OSS")
VSCODE_KEY = "workbench.colorCustomizations"


def vscode_colors(p):
    return {
        "foreground": p["text"], "focusBorder": p["accent"],
        "editor.background": p["_bg"], "editor.foreground": p["text"],
        "editor.lineHighlightBackground": p["surface1"],
        "editor.selectionBackground": p["accent"] + "55",
        "editorCursor.foreground": p["accent"],
        "editorLineNumber.foreground": p["muted2"],
        "editorLineNumber.activeForeground": p["text"],
        "editorWidget.background": p["surface2"],
        "editorSuggestWidget.background": p["surface2"],
        "editorSuggestWidget.selectedBackground": p["surface3"],
        "editorError.foreground": p["error"], "editorWarning.foreground": p["warning"],
        "editorGroupHeader.tabsBackground": p["_bg"],
        "tab.activeBackground": p["surface1"], "tab.inactiveBackground": p["_bg"],
        "tab.activeForeground": p["text"], "tab.inactiveForeground": p["muted2"],
        "tab.activeBorderTop": p["accent"],
        "sideBar.background": p["_bg"], "sideBar.foreground": p["text"],
        "sideBarSectionHeader.background": p["surface1"],
        "activityBar.background": p["_bg"], "activityBar.foreground": p["accent"],
        "activityBar.inactiveForeground": p["muted2"],
        "activityBarBadge.background": p["accent"], "activityBarBadge.foreground": p["_bg"],
        "statusBar.background": p["surface1"], "statusBar.foreground": p["text"],
        "titleBar.activeBackground": p["_bg"], "titleBar.activeForeground": p["text"],
        "titleBar.inactiveBackground": p["_bg"], "titleBar.inactiveForeground": p["muted2"],
        "panel.background": p["_bg"], "panel.border": p["muted3"],
        "terminal.background": p["_bg"], "terminal.foreground": p["text"],
        "button.background": p["accent"], "button.foreground": p["_bg"],
        "input.background": p["surface2"], "input.foreground": p["text"],
        "dropdown.background": p["surface2"],
        "list.activeSelectionBackground": p["surface3"],
        "list.inactiveSelectionBackground": p["surface2"],
        "list.hoverBackground": p["surface2"],
        "badge.background": p["accent"], "badge.foreground": p["_bg"],
        "progressBar.background": p["accent"],
        "scrollbarSlider.background": p["muted3"] + "80",
        "gitDecoration.modifiedResourceForeground": p["warning"],
        "gitDecoration.untrackedResourceForeground": p["success"],
    }


def json_indent(text):
    """The indent of the first indented line, so a rewrite keeps the user's style."""
    m = re.search(r"\n([ \t]+)\S", text)
    if not m:
        return 4
    return "\t" if m.group(1).startswith("\t") else len(m.group(1))


def apply_vscode(p):
    themed = []
    for product in VSCODE_PRODUCTS:
        path = os.path.join(config_dir(), product, "User", "settings.json")
        text = read_text(path)
        if text is None:
            continue
        try:
            data = json.loads(text) if text.strip() else {}
        except ValueError:
            # Comments or trailing commas: rewriting would drop them.
            warn(f"{product}: {path} is not plain JSON; colors not applied")
            continue
        if not isinstance(data, dict):
            warn(f"{product}: {path} is not a JSON object; colors not applied")
            continue
        orig = os.path.join(state_dir(), f"vscode-{product}.orig.json")
        if not os.path.exists(orig):
            saved = {VSCODE_KEY: data[VSCODE_KEY]} if VSCODE_KEY in data else {}
            write_atomic(orig, json.dumps(saved, indent=2) + "\n")
        # The user's own customizations stay underneath; ours win on shared keys.
        try:
            with open(orig) as f:
                mine = json.load(f).get(VSCODE_KEY)
        except (OSError, ValueError, AttributeError):
            mine = None
        data[VSCODE_KEY] = {**(mine if isinstance(mine, dict) else {}), **vscode_colors(p)}
        new = json.dumps(data, indent=json_indent(text), ensure_ascii=False) + "\n"
        if new != text:
            edit_in_place(path, new)
        themed.append(product)
    return ", ".join(themed) or None


TARGETS = (
    ("gtk4", apply_gtk4),
    ("cava", apply_cava),
    ("btop", apply_btop),
    ("qtct", apply_qtct),
    ("vscode", apply_vscode),
)


def main(argv):
    if len(argv) != 2 or argv[0] != "apply":
        print(USAGE, file=sys.stderr)
        return 2
    try:
        palette = load_palette(argv[1])
    except PaletteError as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return 1
    # One app failing never stops the others.
    failed = []
    for name, apply in TARGETS:
        try:
            result = apply(palette)
        except Exception as e:  # noqa: BLE001 — reported, then the next app runs
            warn(f"{name}: {e}")
            failed.append(name)
            continue
        if result:
            print(f"{result} themed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
