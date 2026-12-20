#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes a Firefox theme from a theme pack (crimson-gtk/THEME-PACKS.md): Crimson Banner's own, with its tab strip in
the pack's glass tint.

Usage: from-pack.py PACK.crimson-theme OUT.xpi

The accent needs nothing from the pack: like the shipped theme, this one names the accent keys AccentColor, so
Firefox draws them in the system's accent, which the pack sets. What a pack adds is the glass: a tinted pack's tab
strip takes its tint, deepened as the taskbar's is (Crimson.Theme.taskbar_tint) and mixed into the graphite (or, on
light, the soft grey) only as far as the tab strip's text keeps 4.5:1. A pack without a tint gives the shipped colours.

The add-on is unsigned, so release Firefox won't install it (README.md, "Signing"): it's for a pack's author to sign
on addons.mozilla.org under their own account, or for Firefox ESR, Developer Edition and Nightly with
xpinstall.signatures.required set to false. The shipped theme stays the system's default.
"""
import configparser
import copy
import importlib.util
import json
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
GROUP = "Crimson Banner Theme"
HEX = re.compile(r"#[0-9A-Fa-f]{6}")
SMOKE = "#101014"     # Crimson.Theme.TASKBAR_SMOKE


def fail(msg):
    sys.exit("from-pack: " + msg)


def read_pack(path):
    """The pack's name, accent, tint and opacity, checked as crimson-gtk/themepack.vala checks them."""
    text = pathlib.Path(path).read_text(encoding="utf-8")
    if len(text) > 16384:
        fail("the file is too large to be a theme pack")
    cp = configparser.ConfigParser(interpolation=None, strict=True)
    cp.optionxform = str
    try:
        cp.read_string(text)
    except configparser.Error as e:
        fail(f"not a theme pack: {e}")
    if cp.sections() != [GROUP]:
        fail(f"a theme pack has one section, [{GROUP}]")
    p = cp[GROUP]
    if not p.get("Format", "").strip().isdigit() or int(p["Format"]) != 1:
        fail("this reads Format 1 packs")
    name = p.get("Name", "").strip()
    if not name or len(name) > 60 or any(ord(c) < 32 for c in name):
        fail("the pack's Name is missing or unusable")
    accent = p.get("Accent", "").strip().upper()
    if not HEX.fullmatch(accent):
        fail("Accent is #RRGGBB")
    tint = p.get("GlassTint", "").strip()
    if tint not in ("", "accent") and not HEX.fullmatch(tint):
        fail("GlassTint is empty, accent or #RRGGBB")
    opacity = p.get("GlassOpacity", "60").strip()
    if not opacity.isdigit() or not 30 <= int(opacity) <= 100:
        fail("GlassOpacity is 30 to 100")
    return name, accent, tint, int(opacity)


def rgb(h):
    return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))


def hexof(c):
    return "#%02X%02X%02X" % tuple(int(min(max(v, 0), 1) * 255 + 0.5) for v in c)


def approx_lum(c):
    """crimson-gtk's luminance (a cubic for sRGB's curve), so the deepening matches the taskbar's to the bit."""
    lin = [v * (0.012522878 + v * (0.682171111 + v * 0.305306011)) for v in c]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def lum(c):
    """WCAG's own, as test.sh measures."""
    lin = [v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def ratio(a, b):
    la, lb = sorted((lum(rgb(a)), lum(rgb(b))), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def taskbar_tint(tint, accent):
    """Crimson.Theme.taskbar_tint: the tint, deepened in its own hue until white keeps 4.5:1 on it."""
    c = rgb(SMOKE if tint == "" else accent if tint == "accent" else tint)
    keep = 1.0
    if approx_lum(c) > 0.18:
        low, high = 0.0, 1.0
        for _ in range(16):
            mid = (low + high) / 2
            if approx_lum(tuple(v * mid for v in c)) > 0.18:
                high = mid
            else:
                low = mid
        keep = low
    return hexof(tuple(v * keep for v in c))


def mix(base, top, k):
    a, b = rgb(base), rgb(top)
    return hexof(tuple(a[i] * (1 - k) + b[i] * k for i in range(3)))


def tinted(base, tint, most, text):
    """base with as much of tint as `most` allows and `text` keeps 4.5:1 on it."""
    k = most
    while k > 0:
        c = mix(base, tint, k)
        if ratio(text, c) >= 4.6:      # a little over 4.5, for the rounding of the colours Firefox draws
            return c
        k -= 0.02
    return base


def manifest(pack):
    name, accent, tint, opacity = pack
    m = json.loads((HERE / "theme" / "manifest.json").read_text())
    out = copy.deepcopy(m)
    slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-") or "theme"
    out["name"] = f"Crimson Banner: {name}"[:45]
    out["description"] = (f"The Crimson Banner OS theme pack {name}, for Firefox. The accent is the system's own "
                          "(AccentColor).")
    out["browser_specific_settings"]["gecko"]["id"] = f"{slug[:40]}@crimson-banner-theme-pack"
    if tint == "":
        return out
    share = opacity / 100
    deep = taskbar_tint(tint, accent)
    pale = accent if tint == "accent" else tint
    d, l = out["dark_theme"]["colors"], out["theme"]["colors"]
    d["frame"] = tinted(m["dark_theme"]["colors"]["frame"], deep, 0.7 * share, d["tab_background_text"])
    d["frame_inactive"] = tinted(m["dark_theme"]["colors"]["frame_inactive"], deep, 0.5 * share, d["tab_background_text"])
    l["frame"] = tinted(m["theme"]["colors"]["frame"], pale, 0.3 * share, l["tab_background_text"])
    l["frame_inactive"] = tinted(m["theme"]["colors"]["frame_inactive"], pale, 0.2 * share, l["tab_background_text"])
    return out


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    m = manifest(read_pack(sys.argv[1]))
    spec = importlib.util.spec_from_file_location("build_xpi", HERE / "build-xpi.py")
    build = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(build)
    files = build.theme_files()
    files["manifest.json"] = (json.dumps(m, indent=2, ensure_ascii=False) + "\n").encode()
    pathlib.Path(sys.argv[2]).write_bytes(build.unsigned(files))
    print(sys.argv[2])


if __name__ == "__main__":
    main()
