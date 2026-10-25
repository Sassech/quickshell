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
"""
import json
import os
import re
import shutil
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
            base = os.path.join(state_dir(), "gtk4-base.css")
            os.makedirs(state_dir(), exist_ok=True)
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


TARGETS = (
    ("gtk4", apply_gtk4),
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
