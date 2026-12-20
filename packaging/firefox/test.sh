#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The Firefox theme (packaging/firefox): its manifest uses only Firefox's theme keys, light and dark name the same
# ones, text is readable on what it sits on (WCAG AA, 4.5:1; icons 3:1), the accent is the system's (AccentColor), the
# pictures are there, both policies install this version from where the package puts it, and the add-on file comes
# out the same twice. Run by ./check.sh (packaging).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
python3 -I - "$here" <<'PY'
import json, pathlib, re, sys
here = pathlib.Path(sys.argv[1])
def fail(msg):
    sys.exit("firefox theme: " + msg)

m = json.loads((here / "theme/manifest.json").read_text())
gid = m["browser_specific_settings"]["gecko"]["id"]
ver = m["version"]
if not re.fullmatch(r"\d+(\.\d+){0,3}", ver):
    fail(f"version {ver!r} isn't one Firefox takes")

# Firefox's theme colours (toolkit/components/extensions/schemas/theme.json), less the deprecated ones
KNOWN = set("""tab_selected frame frame_inactive tab_background_text tab_background_separator tab_loading tab_text
tab_line toolbar toolbar_text bookmark_text toolbar_field toolbar_field_text toolbar_field_border toolbar_top_separator
toolbar_bottom_separator toolbar_vertical_separator icons icons_attention button_background_hover
button_background_active popup popup_text popup_border toolbar_field_focus toolbar_field_text_focus
toolbar_field_border_focus popup_highlight popup_highlight_text ntp_background ntp_card_background ntp_text sidebar
sidebar_border sidebar_text sidebar_highlight sidebar_highlight_text toolbar_field_highlight
toolbar_field_highlight_text""".split())
# named as the system's accent, never a fixed colour: with a theme installed Firefox stops using the system's accent
# and draws these in its own blue, so the theme passes the system colours through (Firefox resolves them when it
# applies the theme). A person's Blue or Green in Settings then reaches Firefox too (DESIGN.md: design for any accent)
ACCENT = {"tab_line": "AccentColor", "tab_loading": "AccentColor", "icons_attention": "AccentColor",
          "toolbar_field_border_focus": "AccentColor", "popup_highlight": "AccentColor",
          "popup_highlight_text": "AccentColorText", "toolbar_field_highlight": "AccentColor",
          "toolbar_field_highlight_text": "AccentColorText", "sidebar_highlight": "AccentColor",
          "sidebar_highlight_text": "AccentColorText"}

def rgba(s):
    s = s.strip()
    if re.fullmatch(r"#[0-9A-Fa-f]{6}", s):
        return tuple(int(s[i:i + 2], 16) for i in (1, 3, 5)) + (1.0,)
    g = re.fullmatch(r"rgba\((\d+), (\d+), (\d+), (0|1|0?\.\d+)\)", s)
    if g and all(int(x) <= 255 for x in g.groups()[:3]):
        return tuple(int(x) for x in g.groups()[:3]) + (float(g.group(4)),)
    fail(f"colour {s!r}: write #RRGGBB or rgba(r, g, b, a)")

def over(top, base):
    a = top[3]
    return tuple(top[i] * a + base[i] * (1 - a) for i in range(3)) + (1.0,)

def lum(c):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = (ch(v) for v in c[:3])
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

def ratio(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)

PAIRS = [("tab_text", "tab_selected", 4.5), ("tab_background_text", "frame", 4.5),
         ("tab_background_text", "frame_inactive", 4.5), ("toolbar_text", "toolbar", 4.5), ("icons", "toolbar", 3.0),
         ("toolbar_field_text", "toolbar_field", 4.5), ("toolbar_field_text_focus", "toolbar_field_focus", 4.5),
         ("popup_text", "popup", 4.5), ("sidebar_text", "sidebar", 4.5), ("ntp_text", "ntp_background", 4.5),
         ("ntp_text", "ntp_card_background", 4.5)]

def check(m, label):
    keys = None
    for scheme in ("theme", "dark_theme"):
        th = m.get(scheme) or fail(f"no {scheme}")
        c = th["colors"]
        unknown = set(c) - KNOWN
        if unknown:
            fail(f"{label}: {scheme}: not Firefox theme colours: {sorted(unknown)}")
        for k, want in ACCENT.items():
            if c.get(k) != want:
                fail(f"{label}: {scheme}: {k} should be {want} (the system's accent), is {c.get(k)!r}")
        if keys is not None and set(c) != keys:
            fail(f"{label}: light and dark name different colours: {sorted(set(c) ^ keys)}")
        keys = set(c)
        col = {k: rgba(v) for k, v in c.items() if k not in ACCENT}
        for k in ("frame", "frame_inactive", "tab_selected", "toolbar", "toolbar_field", "toolbar_field_focus", "popup", "sidebar", "ntp_background", "ntp_card_background"):
            if col[k][3] != 1:
                fail(f"{label}: {scheme}: {k} must be opaque: text is measured against it")
        for fg, bg, need in PAIRS:
            r = ratio(over(col[fg], col[bg]), col[bg])
            if r < need:
                fail(f"{label}: {scheme}: {fg} on {bg} is {r:.2f}:1, under {need}:1")
        imgs = th.get("images", {}).get("additional_backgrounds", [])
        for img in imgs:
            if not (here / "theme" / img).is_file():
                fail(f"{label}: {scheme}: no picture {img}")
        props = th.get("properties", {})
        for p in ("additional_backgrounds_alignment", "additional_backgrounds_tiling"):
            if len(props.get(p, [])) != len(imgs):
                fail(f"{label}: {scheme}: {p} needs one entry a picture")

check(m, "theme/manifest.json")

# a theme pack's Firefox theme (from-pack.py, crimson-gtk/THEME-PACKS.md) meets the same checks: each pack we ship,
# and a pale tint at full opacity; the house pack gives the shipped colours
import importlib.util
spec = importlib.util.spec_from_file_location("from_pack", here / "from-pack.py")
fp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fp)
packs = sorted((here / "../../crimson-gtk/data/themes").glob("*.crimson-theme"))
if not packs:
    fail("no theme packs in crimson-gtk/data/themes")
for pack in packs:
    made = fp.manifest(fp.read_pack(pack))
    check(made, pack.name)
    if pack.name == "crimson-banner.crimson-theme":
        for scheme in ("theme", "dark_theme"):
            if made[scheme] != m[scheme]:
                fail(f"{pack.name}: the house pack should give the shipped colours ({scheme})")
    elif made["dark_theme"]["colors"]["frame"] == m["dark_theme"]["colors"]["frame"]:
        fail(f"{pack.name}: a tinted pack's tab strip should take its tint")
for tint in ("#FFEB3B", "#FFFFFF", "#00FF00", "accent"):
    check(fp.manifest(("Pale", "#0078D4", tint, 100)), f"a pack tinted {tint}")
# the glass deepened as crimson-gtk's taskbar_tint does (crimson-gtk/test/css.vala has the same cases)
if (fp.taskbar_tint("", "#C8102E"), fp.taskbar_tint("#1A2B3C", "#C8102E"), fp.taskbar_tint("accent", "#C8102E")) != (
        "#101014", "#1A2B3C", "#C8102E"):
    fail("from-pack.py's taskbar_tint differs from crimson-gtk's")

files = {p.name for p in (here / "theme").iterdir()}
used = {"manifest.json"} | {i for s in ("theme", "dark_theme") for i in m[s].get("images", {}).get("additional_backgrounds", [])}
if files != used:
    fail(f"theme/ holds files the manifest doesn't use, or lacks some: {sorted(files ^ used)}")

xpi = f"crimson-banner-theme-{ver}.xpi"
for name, url in (("policies.json", f"file:///usr/share/crimson-banner/firefox/{xpi}"),
                  ("policies-flatpak.json", f"file:///app/etc/firefox/{xpi}")):
    e = json.loads((here / name).read_text())["policies"]["ExtensionSettings"]
    if set(e) != {gid}:
        fail(f"{name} must set only {gid}, not {sorted(e)}")
    e = e[gid]
    if e.get("installation_mode") != "normal_installed":
        fail(f"{name}: normal_installed, so a person can switch to another theme")
    if e.get("install_url") != url:
        fail(f"{name}: install_url should be {url}, is {e.get('install_url')}")
pkgbuild = (here / "../arch/PKGBUILD").read_text()
if f"_fxtheme={xpi}" not in pkgbuild:
    fail(f"packaging/arch/PKGBUILD should set _fxtheme={xpi}")
PY
python3 -I "$here/build-xpi.py" "$t/a.xpi" 2>/dev/null
python3 -I "$here/build-xpi.py" "$t/b.xpi" 2>/dev/null
cmp -s "$t/a.xpi" "$t/b.xpi" || { echo "firefox theme: the add-on file differs between two builds" >&2; exit 1; }
python3 -I - "$t/a.xpi" "$here/theme" <<'PY' || { echo "firefox theme: the add-on file isn't the theme" >&2; exit 1; }
import pathlib, sys, zipfile
z = zipfile.ZipFile(sys.argv[1]); theme = pathlib.Path(sys.argv[2])
names = sorted(n for n in z.namelist() if not n.startswith("META-INF/"))
assert names == sorted(p.name for p in theme.iterdir()), names
assert all(z.read(n) == (theme / n).read_bytes() or n == "manifest.json" for n in names)
PY
echo "firefox theme: ok"
