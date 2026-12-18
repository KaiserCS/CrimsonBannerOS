# SPDX-License-Identifier: GPL-3.0-or-later
"""The deck's materials for app icons (DESIGN.md, "Icons" and "Deck"): the glossy key every icon sits on, and the
gradients, sheens and shadows its pictures are made of. branding/app-icons.py and branding/icon-theme.py draw with it.

Every icon is a 256 canvas holding a 240 tile (corners of 54) lit from above like the deck's raised keys: a gloss
from the top, a 1-point inner highlight, a dark outer edge and a short shadow under it. On it stands one object in
a few real materials (porcelain, chrome, cream paper, dark glass, an LCD's red, walnut and maple, the accent's
leather), lit from above with a soft shadow, and one crimson signal (#C8102E): the lamp, the needle, today.

Only SVG 1.1 that librsvg and Qt SVG 6.7+ both draw: linear and radial gradients, clip paths, and one Gaussian
blur filter for shadows.
"""
import math

RED = "#C8102E"
INK = "#0C0C0E"

# gradients run top to bottom (light from above) unless named otherwise; all are objectBoundingBox, so any shape
# can take any material
_V = 'x1="0" y1="0" x2="0" y2="1"'


def _lin(id_, stops, coords=_V):
    s = "".join(f'<stop offset="{o}" stop-color="{c}"{"" if a == 1 else f" stop-opacity=\"{a}\""}/>'
                for o, c, a in ((x + (1,))[:3] for x in stops))
    return f'<linearGradient id="{id_}" {coords}>{s}</linearGradient>'


def _rad(id_, stops, cx=0.5, cy=0.5, r=0.5, fx=None, fy=None):
    s = "".join(f'<stop offset="{o}" stop-color="{c}"{"" if a == 1 else f" stop-opacity=\"{a}\""}/>'
                for o, c, a in ((x + (1,))[:3] for x in stops))
    f = (f' fx="{fx}"' if fx is not None else "") + (f' fy="{fy}"' if fy is not None else "")
    return f'<radialGradient id="{id_}" cx="{cx}" cy="{cy}" r="{r}"{f}>{s}</radialGradient>'


DEFS = "".join([
    # the key: graphite lit from the top
    _lin("key", [(0, "#404047"), (0.45, "#2A2A2F"), (1, "#0C0C0E")]),
    _lin("key-gloss", [(0, "#FFFFFF", 0.17), (0.42, "#FFFFFF", 0.05), (0.5, "#FFFFFF", 0)]),
    _lin("key-rim", [(0, "#FFFFFF", 0.42), (0.18, "#FFFFFF", 0.10), (0.7, "#FFFFFF", 0.03), (1, "#FFFFFF", 0.08)]),
    # materials
    _lin("porcelain", [(0, "#FFFFFF"), (0.55, "#E6E6EC"), (1, "#B9B9C2")]),
    _lin("silver", [(0, "#F4F4F7"), (1, "#A4A4AE")]),
    _lin("chrome", [(0, "#FCFCFE"), (0.46, "#CDCDD5"), (0.5, "#8F8F99"), (0.78, "#C4C4CC"), (1, "#E8E8EE")]),
    _lin("chrome-h", [(0, "#8F8F99"), (0.3, "#F4F4F8"), (0.55, "#B6B6BF"), (1, "#6E6E78")], 'x1="0" y1="0" x2="1" y2="0"'),
    _lin("steel", [(0, "#DADAE0"), (1, "#8A8A94")]),
    _lin("plastic", [(0, "#5A5A63"), (0.5, "#34343A"), (1, "#1C1C20")]),
    _lin("bezel", [(0, "#4A4A52"), (1, "#141417")]),
    _lin("glass", [(0, "#1E1E23"), (1, "#050506")]),
    _lin("paper", [(0, "#FFFDF6"), (1, "#EDE4CB")]),
    _lin("paper-w", [(0, "#FFFFFF"), (1, "#E4E4EA")]),
    _lin("red", [(0, "#F0465A"), (0.5, RED), (1, "#7E0A1C")]),
    _lin("leather", [(0, "#B8233C"), (1, "#6A0716")]),
    _lin("walnut", [(0, "#8C5A38"), (1, "#4A2814")]),
    _lin("maple", [(0, "#EFD3A2"), (1, "#C49660")]),
    _lin("brass", [(0, "#F6DF97"), (0.5, "#D3A646"), (1, "#8F6420")]),
    _lin("amber", [(0, "#FFC46B"), (1, "#E58A12")]),
    _lin("sky", [(0, "#8FB3D6"), (1, "#DCE7F1")]),
    _lin("felt", [(0, "#2F6B45"), (1, "#173A25")]),
    # light on an object: a sheen over its top half, a shade along its foot
    _lin("sheen", [(0, "#FFFFFF", 0.62), (0.48, "#FFFFFF", 0.10), (0.5, "#FFFFFF", 0)]),
    _lin("soft-sheen", [(0, "#FFFFFF", 0.35), (0.6, "#FFFFFF", 0)]),
    _lin("shade", [(0.55, "#000000", 0), (1, "#000000", 0.28)]),
    _lin("glare", [(0, "#FFFFFF", 0.30), (1, "#FFFFFF", 0.02)], 'x1="0" y1="0" x2="0.6" y2="1"'),
    # domes and lamps
    _rad("dome-red", [(0, "#FF8A96"), (0.35, "#E8243A"), (0.85, RED), (1, "#6E0818")], cx=0.5, cy=0.4, r=0.6, fx=0.45, fy=0.3),
    _rad("glow-red", [(0, RED, 0.75), (1, RED, 0)]),
    _rad("glow-amber", [(0, "#FFB347", 0.55), (1, "#FFB347", 0)]),
    _rad("ball", [(0, "#FFFFFF"), (0.6, "#DDDDE4"), (1, "#8E8E98")], cx=0.5, cy=0.5, r=0.6, fx=0.35, fy=0.3),
    _rad("lens", [(0, "#3C4656"), (0.55, "#10131A"), (1, "#000000")], fx=0.42, fy=0.38),
    _rad("vignette", [(0.6, "#000000", 0), (1, "#000000", 0.45)]),
    # one soft shadow under every object, cast downwards by the light from above
    '<filter id="lift" x="-25%" y="-20%" width="150%" height="155%" color-interpolation-filters="sRGB">'
    '<feGaussianBlur in="SourceAlpha" stdDeviation="4.5"/><feOffset dy="6" result="b"/>'
    '<feColorMatrix in="b" type="matrix" values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 0.55 0" result="s"/>'
    '<feMerge><feMergeNode in="s"/><feMergeNode in="SourceGraphic"/></feMerge></filter>',
    '<filter id="blur" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="5"/></filter>',
    '<filter id="blur2" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="2"/></filter>',
    '<clipPath id="tile-clip"><rect x="8" y="8" width="240" height="240" rx="54"/></clipPath>',
])

# the key every icon stands on
TILE = """<rect x="8" y="12" width="240" height="240" rx="54" fill="#000000" fill-opacity="0.5" filter="url(#blur2)"/>
  <rect x="8" y="8" width="240" height="240" rx="54" fill="url(#key)"/>
  <rect x="8" y="8" width="240" height="240" rx="54" fill="url(#key-gloss)"/>
  <rect x="9.5" y="9.5" width="237" height="237" rx="52.5" fill="none" stroke="url(#key-rim)" stroke-width="2"/>
  <rect x="8.5" y="8.5" width="239" height="239" rx="53.5" fill="none" stroke="#000000" stroke-opacity="0.75"/>"""


def page(body, what, who="Crimson Banner icon theme", src="branding/icon-theme.py"):
    """A whole icon: the key with <body> on it."""
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!-- SPDX-License-Identifier: GPL-3.0-or-later  {who}: {what}, on the deck's graphite key. {src} -->
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 256 256" width="256" height="256">
  <defs>{DEFS}</defs>
  {TILE}
  {body.strip()}
</svg>
"""


# ───────────── small helpers for pictures ─────────────

def lift(*parts):
    """An object standing off the key: its parts, with one shadow under them all."""
    return f'<g filter="url(#lift)">{"".join(parts)}</g>'


def rect(x, y, w, h, r=0, fill="url(#porcelain)", stroke=None, sw=2, extra=""):
    s = f' stroke="{stroke}" stroke-width="{sw}"' if stroke else ""
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}"{s}{extra}/>'


def circle(cx, cy, r, fill="url(#porcelain)", stroke=None, sw=2, extra=""):
    s = f' stroke="{stroke}" stroke-width="{sw}"' if stroke else ""
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}"{s}{extra}/>'


def path(d, fill="url(#porcelain)", stroke=None, sw=2, extra=""):
    s = f' stroke="{stroke}" stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round"' if stroke else ""
    return f'<path d="{d}" fill="{fill}"{s}{extra}/>'


def key(x, y, w, h, r, fill="url(#porcelain)"):
    """A raised key in a material: its body, a dark edge, the gloss from the top and a fine top highlight."""
    return (rect(x, y, w, h, r, fill, "#000000", 1.5, ' stroke-opacity="0.55"')
            + rect(x, y, w, h, r, "url(#soft-sheen)")
            + rect(x + 1.5, y + 1.5, w - 3, h - 3, max(r - 1.5, 0), "none", "#FFFFFF", 1, ' stroke-opacity="0.35"'))


def lamp(cx, cy, r):
    """A lit crimson lamp: a glossy dome with its glow."""
    return (circle(cx, cy, r * 2.2, "url(#glow-red)") + circle(cx, cy, r, "url(#dome-red)", "#4A0410", 1)
            + f'<ellipse cx="{cx}" cy="{cy - r * 0.45}" rx="{r * 0.55}" ry="{r * 0.3}" fill="#FFFFFF" fill-opacity="0.75"/>')


def lines(x, ys, widths, h=8, fill="#B4B4BC"):
    return "".join(rect(x, y, w, h, h / 2, fill) for y, w in zip(ys, widths))


# ───────────── parts more than one picture uses ─────────────

def segs(x, y, n, w=9, h=22, gap=6):
    """An LCD's lit figures, as red bars (no text in an icon)."""
    return "".join(rect(x + i * (w + gap), y, w, h, 2, "#F02028") for i in range(n))


def screen(x, y, w, h, r, body=""):
    """Dark glass in a bezel, its content under a curved sheen."""
    return (rect(x, y, w, h, r, "url(#glass)") + body
            + path(f"M {x + r} {y + 3} L {x + w - r} {y + 3} Q {x + w - 4} {y + 3} {x + w - 4} {y + r} "
                   f"L {x + w - 4} {y + h * 0.42} Q {x + w / 2} {y + h * 0.30} {x + 4} {y + h * 0.48} L {x + 4} {y + r} "
                   f"Q {x + 4} {y + 3} {x + r} {y + 3} Z", "url(#glare)"))


def tick_ring(cx, cy, r, n=12, long_every=3, w=5, colour="#3A3A42"):
    out = []
    for i in range(n):
        a = 2 * math.pi * i / n
        l = 12 if i % long_every == 0 else 6
        x1, y1 = cx + (r - l) * math.sin(a), cy - (r - l) * math.cos(a)
        x2, y2 = cx + r * math.sin(a), cy - r * math.cos(a)
        out.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{colour}" '
                   f'stroke-width="{w if i % long_every == 0 else 3}" stroke-linecap="round"/>')
    return "".join(out)


def reel(cx, cy):
    return (circle(cx, cy, 17, "url(#glass)") + circle(cx, cy, 11, "url(#paper-w)", "#000000", 1)
            + "".join(f'<rect x="{cx - 2}" y="{cy - 11}" width="4" height="7" fill="#3A3A42" transform="rotate({a} {cx} {cy})"/>'
                      for a in (0, 60, 120, 180, 240, 300)))


def gear(cx, cy, r_out, r_in, teeth=8, tw=0.42):
    """A gear's outline: <teeth> flat-topped teeth between radii r_in and r_out."""
    pts = []
    step = 2 * math.pi / teeth
    for i in range(teeth):
        a = i * step
        for da, r in ((-step / 2 + 0.06, r_in), (-tw / 2 - 0.08, r_in), (-tw / 2 + 0.02, r_out), (tw / 2 - 0.02, r_out), (tw / 2 + 0.08, r_in)):
            pts.append((cx + r * math.sin(a + da), cy - r * math.cos(a + da)))
    return "M " + " L ".join(f"{x:.1f} {y:.1f}" for x, y in pts) + " Z"


def block(x, y, fill="url(#porcelain)", s=34):
    return key(x, y, s, s, 6, fill)


def page_sheet(x, y, w, h, fill="url(#paper-w)"):
    return rect(x, y, w, h, 6, fill, "#000000", 1.5, ' stroke-opacity="0.35"')


def monitor(body):
    return (rect(36, 44, 184, 148, 22, "url(#bezel)", "#000000", 2) + rect(36, 44, 184, 148, 22, "url(#soft-sheen)")
            + screen(52, 58, 152, 112, 16, body)
            + rect(100, 192, 56, 14, 0, "url(#steel)") + rect(76, 204, 104, 12, 6, "url(#steel)", "#000000", 1.5))


def pen(x1, y1, x2, y2):
    """A fountain pen from its cap (x1, y1) to its nib (x2, y2)."""
    a = math.degrees(math.atan2(y2 - y1, x2 - x1))
    l = math.hypot(x2 - x1, y2 - y1)
    return (f'<g transform="translate({x1} {y1}) rotate({a:.1f})">'
            + rect(0, -9, l * 0.72, 18, 9, "url(#plastic)", "#000000", 1.5)
            + rect(l * 0.30, -9, 8, 18, 0, "url(#brass)")
            + path(f"M {l * 0.72} -8 L {l} 0 L {l * 0.72} 8 Z", "url(#chrome)", "#000000", 1)
            + rect(4, -7, l * 0.68, 5, 2.5, "#FFFFFF", extra=' fill-opacity="0.25"')
            + '</g>')



def graticule(cx, cy, r, tilt=22, turn=15, lons=range(-75, 90, 30), lats=(-60, -30, 30, 60)):
    """A globe's meridians and parallels as one path, its pole tipped <tilt> degrees towards the viewer, the far
    side left out; and the equator as a path of its own."""
    t = math.radians(tilt)

    def proj(lat, lon):
        la, lo = math.radians(lat), math.radians(lon + turn)
        x, y, z = math.cos(la) * math.sin(lo), math.sin(la), math.cos(la) * math.cos(lo)
        y, z = y * math.cos(t) - z * math.sin(t), y * math.sin(t) + z * math.cos(t)
        return cx + r * x, cy - r * y, z

    def poly(pts):
        runs, run = [], []
        for x, y, z in pts:
            if z > 0:
                run.append(f"{x:.1f} {y:.1f}")
            elif run:
                runs.append(run)
                run = []
        runs.append(run)
        return "".join("M " + " L ".join(s) + " " for s in runs if len(s) > 1)

    grid = "".join(poly([proj(la, lo) for la in range(-90, 91, 3)]) for lo in lons)
    grid += "".join(poly([proj(la, lo) for lo in range(-180, 181, 3)]) for la in lats)
    return grid, poly([proj(0, lo) for lo in range(-180, 181, 3)])
