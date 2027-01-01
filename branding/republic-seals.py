#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The seals of the fourteen republics, companions to their flags (republic-flags-scenic.py), and for those of
the union, the party, the Army and the Navy, after theirs (flag-concept.py).
Adopted by vote, 1 Jan 2027 (README.md).

They follow what the emblems of the Soviet republics had in common: one frame for all, a rising sun, a wreath of what the
country grows with a different plant on each side, and one red ribbon wound down both sides of it, which carries the
workers' motto, in a second language on the right where one is widely spoken, and gathers the stems at the foot under
the republic's name. Inside is each flag's own gear, emblem and star, and the quilt block (republic-quilts.py) is
woven into the ribbon's upper turns.

    python3 branding/republic-seals.py

Writes branding/src/seal-*.svg and, with rsvg-convert (librsvg), a PNG of each, on a clear ground, to branding/.
"""
import importlib
import math
import os
import subprocess

flag = importlib.import_module("flag-concept")
art = importlib.import_module("republic-flags")
centres = importlib.import_module("gear-centres")
quilts = importlib.import_module("republic-quilts")
path, line, dot, oval, vein = art.path, art.line, art.dot, art.oval, art.vein
RED, WHITE, GOLD = flag.RED, flag.WHITE, flag.GOLD
W, H, CX, CY, RING = 1200, 1200, 600, 548, 462
EDGE = "#14160F"                    # a dark line round each leaf, so the wreath holds on any ground


def at(x, y, deg, body, k=1.0):
    return f'<g transform="translate({x:.1f} {y:.1f}) rotate({deg:.1f}) scale({k:g})">{body}</g>'


def edged(d, fill, w=5):
    return path(d, fill, f' stroke="{EDGE}" stroke-width="{w}" stroke-linejoin="round"')


# The plants. Each is drawn growing upwards from (0, 0), and gives what stands at one station of the wreath: the leaves
# or grains on both sides, and the fruit that comes at every second one.

def leaf(light, dark, long=78, wide=24):
    d = f"M0 0C{-wide} {-long * .3:g} {-wide} {-long * .7:g} 0 {-long}C{wide} {-long * .7:g} {wide} {-long * .3:g} 0 0Z"
    return edged(d, light) + path(f"M0 0V{-long}C{wide} {-long * .7:g} {wide} {-long * .3:g} 0 0Z", dark) + line(f"M0 -4V{-long + 10}", "#DCE8B0", 2.5)


def spray(light, dark, fruit="", every=2, long=78, wide=24):
    """Leaves in pairs, and fruit between them."""
    one = leaf(light, dark, long, wide)
    return lambda i: at(-6, 0, -48, one) + at(6, 0, 48, one) + (fruit if i % every == 1 else "")


def round_fruit(r, fill, low, glow, spots=((0, -8),)):
    return "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{fill}" stroke="{EDGE}" stroke-width="5"/>'
                   + path(f"M{x + r * .3:.1f} {y - r * .9:.1f}A{r * .95:.1f} {r * .95:.1f} 0 0 1 {x - r * .5:.1f} {y + r * .8:.1f}A{r * 1.25:.1f} {r * 1.25:.1f} 0 0 0 {x + r * .3:.1f} {y - r * .9:.1f}Z", low)
                   + oval(x - r * .35, y - r * .4, r * .24, r * .16, glow, -35) for x, y in spots)


def grain(light, dark):
    one = edged("M0 0C-22 -12 -24 -42 0 -62C24 -42 22 -12 0 0Z", light) + path("M0 0V-62C24 -42 22 -12 0 0Z", dark)
    return lambda i: (line("M-20 -30L-50 -84M20 -30L50 -84", dark, 3.5) + at(-7, 0, -36, one) + at(7, 0, 36, one)
                      + at(0, -14, 0, one, .8))


def conifer(light, dark):
    needles = "".join(at(0, 0, a, edged("M-6 0L-2 -66H2L6 0Z", light if a < 0 else dark, 2)) for a in (-78, 78, -58, 58, -38, 38, -18, 18, 0))
    return lambda i: needles


def cane(light, dark):
    def one(i):
        blade = edged("M0 0C-34 -18 -58 -52 -66 -104C-38 -74 -14 -50 0 -18Z", light)
        return (at(0, 0, 0, blade) + f'<g transform="scale(-1 1)">{blade.replace(light, dark)}</g>'
                + edged("M-15 8V-44H15V8Z", "#B9A24C") + path("M3 8V-44H15V8Z", "#8B7632") + line("M-15 -18H15", "#5D4E22", 4))
    return one


def cotton(i):
    boll = (edged("M-34 -2C-44 -22 -34 -34 -22 -34C-20 -52 20 -52 22 -34C34 -34 44 -22 34 -2C22 12 -22 12 -34 -2Z", "#F4F1E8")
            + line("M0 -44V4M-20 -32Q-10 -20 -14 0M20 -32Q10 -20 14 0", "#C9C3B2", 4)
            + path("M-30 2C-16 -6 -8 4 0 -8C8 4 16 -6 30 2C20 20 -20 20 -30 2Z", "#7A5A36"))
    one = leaf("#7C9A52", "#5B7739", 74, 26)
    return at(-8, 0, -58, one) + at(8, 0, 58, one) + (at(0, -4, 0, boll, 1.12) if i % 2 else "")


def corn(i):
    ear = edged("M0 8C-26 0 -28 -60 0 -92C28 -60 26 0 0 8Z", "#F2C14B") + "".join(
        dot(x, y, 4.6, "#C98E2C") for y in range(-74, 0, 13) for x in ((-12, 0, 12) if -62 < y else (0,)))
    husk = edged("M0 14C-34 4 -40 -34 -30 -66C-22 -38 -12 -14 0 14Z", "#86A552") + edged("M0 14C34 4 40 -34 30 -66C22 -38 12 -14 0 14Z", "#648240")
    blade = leaf("#86A552", "#648240", 96, 15)
    return at(-6, 0, -62, blade) + at(6, 0, 62, blade) + (ear + husk if i % 2 else "")


def grapes(i):
    vine = edged("M0 0C-14 -6 -34 2 -40 -16C-52 -24 -44 -40 -32 -42C-34 -58 -14 -66 0 -80C14 -66 34 -58 32 -42C44 -40 52 -24 40 -16C34 2 14 -6 0 0Z", "#84A04C")
    vine += line("M0 -4V-66M0 -14L-30 -28M0 -14L30 -28", "#C9DB94", 3)
    bunch = "".join(round_fruit(11.5, "#7A4A86", "#56305F", "#D9BEE0", [(x, y)]) for x, y in (
        (0, 22), (-10, 6), (10, 6), (-19, -11), (0, -11), (19, -11), (-27, -28), (-9, -28), (9, -28), (27, -28)))
    return at(-22, 0, -50, vine, .86) + at(22, 0, 50, vine, .86) + (bunch if i % 2 else "")


def sunflower(i):
    petals = "".join(at(0, -14, a, edged("M0 0C-13 -18 -11 -36 0 -48C11 -36 13 -18 0 0Z", "#F2BC3A", 3.5)) for a in range(0, 360, 30))
    head = petals + dot(0, -14, 22, "#5A3A1E") + "".join(dot(13 * math.sin(a), -14 + 13 * math.cos(a), 2.8, "#A8763C") for a in range(0, 7))
    one = leaf("#7F9C4C", "#5E7A37", 74, 30)
    return at(-8, 0, -60, one) + at(8, 0, 60, one) + (head if i % 2 else "")


def prickly_pear(i):
    spines = line("M-10 -18L-16 -24M8 -30L14 -36M-8 -52L-14 -58M12 -12L18 -18M6 -60L10 -67", "#E9E3C0", 3)
    pad = edged("M0 4C-32 -4 -34 -62 0 -76C34 -62 32 -4 0 4Z", "#7FA063") + path("M0 4C10 -20 10 -52 0 -76C34 -62 32 -4 0 4Z", "#5E8049") + spines
    fruit = "".join(edged(f"M{x} {y}c-12 -4 -12 -26 0 -30c12 4 12 26 0 30Z", "#B03A5B", 4) for x, y in ((-14, -68), (12, -70)))
    side = pad + (fruit if i % 2 else "")
    return at(-10, 0, -40, side, .92) + at(10, 0, 40, side, .92)


def chile(i):
    pod = (edged("M0 0C-20 -6 -24 -34 -14 -58C-8 -74 2 -84 16 -92C10 -74 20 -46 16 -22C14 -8 8 0 0 0Z", "#B4512A")
           + path("M4 -2C14 -30 6 -58 16 -92C10 -74 20 -46 16 -22C14 -8 10 -2 4 -2Z", "#7E3317") + line("M0 2V-8", "#7D8F45", 9))
    one = leaf("#8FA04E", "#6B7C36", 70, 17)
    return at(-4, 0, -66, one) + at(4, 0, 66, one) + at(-10, 0, -24, pod) + at(10, 4, 30, pod)


GREEN, DEEP = "#7F9F55", "#5A7A3C"
APPLE = round_fruit(27, "#C2602F", "#8F3F1C", "#F3C9A0", [(0, -22)]) + line("M0 -48Q2 -58 8 -62", "#5C3A20", 5)
ORANGE = round_fruit(27, "#F0922E", "#C26A18", "#FFDDA6", [(0, -22)])
BERRIES = ((-13, -10), (13, -10), (0, -32))
CRANBERRY = round_fruit(14, "#B8334A", "#7F1E30", "#F0B9C0", BERRIES)
CHERRY = line("M-15 -6Q-8 -48 4 -66Q12 -44 16 -2", "#6B4A2A", 5) + round_fruit(17, "#A32138", "#6D1122", "#EFB3BA", [(-16, -2), (17, 2)])
BLUEBERRY = round_fruit(14, "#5670A8", "#384D7C", "#CFDBF2", BERRIES)
COFFEE = round_fruit(12, "#B23A2E", "#7C221A", "#F2BFB2", ((-14, -6), (14, -6), (0, -26), (-13, -44), (13, -44)))

# Each republic's plants, and its motto, left and right.
# Owner's decision, 31 Dec 2026: all fourteen wreaths stay as drawn. Cotton (Magnolia, Texas) and sugarcane (Florida,
# Hawai'i, Boriken) are kept as a deliberate tribute to the workers who grew them, enslaved and plantation workers among them.
EN = ("WORKERS OF", "THE WORLD,", "UNITE!")
ES = ("\u00A1PROLETARIOS DE", "TODOS LOS PA\u00CDSES,", "UN\u00CDOS!")
FR = ("PROL\u00C9TAIRES DE", "TOUS LES PAYS,", "UNISSEZ-VOUS !")
ALONE = (EN[:2], EN[2:])            # one language runs from the left side to the right
SEALS = {
    "new-england": (conifer("#6C9A66", "#46714A"), spray("#7F9F55", DEEP, CRANBERRY, long=56, wide=20), (EN, FR)),
    "mid-atlantic": (grapes, corn, ALONE),
    "new-dixie": (cotton, grain("#C9B45A", "#96823A"), ALONE),
    "appalachia": (spray("#8C9A48", "#657332", round_fruit(17, "#A9743C", "#7A4E24", "#E8C99A", ((-14, -14), (15, -18)))), spray(GREEN, DEEP, APPLE), ALONE),
    "vermilion": (chile, prickly_pear, (EN, ES)),
    "cascadia": (conifer("#5F9488", "#3D6B62"), spray(GREEN, DEEP, APPLE), ALONE),
    "great-plains": (grain("#F2C04C", "#C48A2C"), sunflower, ALONE),
    "great-lakes": (spray(GREEN, DEEP, CHERRY), corn, ALONE),
    "greater-florida": (spray("#6F9A50", "#4C7436", ORANGE), cane("#8DAA55", "#67853C"), (EN, ES)),
    "greater-texas": (cotton, grain("#E3B04A", "#B07A28"), (EN, ES)),
    "pacifica": (grapes, spray("#6F9A50", "#4C7436", ORANGE), (EN, ES)),
    "alaska": (conifer("#5E8C86", "#3B625F"), spray("#87A067", "#5F7947", BLUEBERRY, long=56, wide=20), ALONE),
    "hawaii": (spray("#5F9450", "#3F6E37", COFFEE), cane("#8DAA55", "#67853C"), ALONE),
    "puerto-rico": (cane("#8DAA55", "#67853C"), spray("#5F9450", "#3F6E37", COFFEE), (ES, EN)),
}


def station(deg, r=RING):
    """A place on the wreath's left half, <deg> from its foot, and the way a plant grows there."""
    a = math.radians(deg)
    return -r * math.sin(a), r * math.cos(a), deg - 90


def branch(plant):
    """The wreath's left half, growing from the foot to the top, with its stem below the ribbon."""
    x, y, _ = station(14)
    x2, y2, _ = station(152)
    stem = f"M84 592Q-20 520 {x:.1f} {y:.1f}A{RING} {RING} 0 0 1 {x2:.1f} {y2:.1f}"
    stalks = "".join(line(d, EDGE, 15) + line(d, "#9A7B45", 7) for d in ("M52 612Q-30 540 -96 470", "M112 578Q0 524 -100 452"))
    n = 19
    return stalks + line(stem, EDGE, 16) + line(stem, "#7C6337", 8) + "".join(
        at(*station(16 + 136 * i / (n - 1)), plant(i), 1.16 - .36 * (i / (n - 1)) ** 2) for i in range(n))


# The ribbon. As on the Soviet republics' emblems it is one length, wound down each side of the wreath and gathered at
# the foot: the quilt block on its upper turns, the motto on its broad ones, a language to a side, and the name below.
FOLD = "#5E0000"                    # the ribbon where it passes behind the wreath
MOTTO = (-402, 274, 22, 130)        # the broad turn on the left: its middle, its slope and half its length
FOOT = 31                           # the name's band reaches this many degrees to each side of the foot


def width(text, size, space):
    glyphs, cmap = art.FONT.getGlyphSet(), art.FONT.getBestCmap()
    units = sum(glyphs[cmap[ord(ch)]].width + space * 1000 for ch in text) - space * 1000
    return units * size / art.FONT["head"].unitsPerEm * art.NARROW


def fitted(text, size, space, room):
    return size * min(1, room / width(text, size, space))


def strip(half, tall):
    """A turn of ribbon, bowed a little, in shade where it goes round the wreath."""
    d = f"M{-half} {-tall}Q0 {-tall - 16} {half} {-tall}V{tall}Q0 {tall - 16} {-half} {tall}Z"
    ends = "".join(f'<g transform="scale({s} 1)">' + path(f"M{-half} {-tall}L{-half + 15} {-tall - 3.5}V{tall - 3.5}L{-half} {tall}Z", "#6E0000") + "</g>" for s in (-1, 1))
    return (path(d, RED) + ends + line(f"M{-half + 20} {-tall + 7}Q0 {-tall - 7} {half - 20} {-tall + 7}M{-half + 20} {tall - 12}Q0 {tall - 26} {half - 20} {tall - 12}", WHITE, 3)
            + path(d, "none", f' stroke="{EDGE}" stroke-width="6" stroke-linejoin="round"'))


def winding(blocks, tall):
    """The ribbon on the left half: what passes behind the wreath, and the turns in front of it."""
    turns = [(*station(deg)[:2], 18, 74 * k, 32 * k, k, block) for deg, k, block in blocks]
    turns.append((*MOTTO, tall, 1, ""))

    def end(turn, s):
        x, y, slope, half, high = turn[:5]
        c, n = math.cos(math.radians(slope)), math.sin(math.radians(slope))
        return [(x + s * half * c - v * n, y + s * half * n + v * c) for v in (-high, high)]

    foot = [(x, y) for x, y, _ in (station(FOOT, 424), station(FOOT, 424 + 2 * tall - 8))]
    behind = ""
    for i, turn in enumerate(turns):
        a = end(turn, 1)
        b = end(turns[i + 1], -1) if i + 1 < len(turns) else foot
        behind += art.poly([a[0], a[1], b[1], b[0]], FOLD, f' stroke="{EDGE}" stroke-width="6" stroke-linejoin="round"')
    front = ""
    for x, y, slope, half, high, k, block in turns:
        quilt = "".join(f'<g transform="translate({q - 17} {v}) scale({34 / quilts.SIZE:.4f})">{block}</g>' for q, v in ((-38, -22), (0, -25), (38, -22)))
        front += at(x, y, slope, strip(round(half, 1), round(high, 1)) + (f'<g transform="scale({k:g})">{quilt}</g>' if block else ""))
    return behind, front


def said(rows, side):
    """The motto's words on the broad turn of one side."""
    x, y, slope, half = MOTTO
    size, step = {1: (54, 0), 2: (38, 41), 3: (29, 31)}[len(rows)]
    size = min(fitted(row, size, .03, 2 * half - 44) for row in rows)
    return at(x * -side, y, slope * -side, "".join(
        art.words(row, 0, round(step * (i - (len(rows) - 1) / 2) - 9 + size * .357, 1), round(size, 1), WHITE, .03) for i, row in enumerate(rows)))


def arched(text, r, size, space=.05):
    """Lettering along the foot of the ring."""
    at_x, out = -width(text, size, space) / 2, ""
    for ch in text:
        w = width(ch, size, 0)
        out += f'<g transform="rotate({-math.degrees((at_x + w / 2) / r):.2f})">{art.words(ch, 0, r, round(size, 1), WHITE)}</g>' if ch != " " else ""
        at_x += w + space * size * art.NARROW
    return out


def foot(name, tall):
    """The band that gathers the wreath, with the name on it in one line or two, and any third line small."""
    inner, outer = 424, 424 + 2 * tall - 8

    def rim(r):
        x, y, _ = station(FOOT - 3, r)
        return f"M{x:.1f} {y:.1f}A{r} {r} 0 0 0 {-x:.1f} {y:.1f}"

    (ax, ay, _), (bx, by, _) = station(FOOT, inner), station(FOOT, outer)
    d = f"M{ax:.1f} {ay:.1f}A{inner} {inner} 0 0 0 {-ax:.1f} {ay:.1f}L{-bx:.1f} {by:.1f}A{outer} {outer} 0 0 1 {bx:.1f} {by:.1f}Z"
    out = edged(d, RED, 6) + line(rim(inner + 11) + rim(outer - 11), WHITE, 3)
    middle = (inner + outer) / 2
    if len(name) == 1:
        size = fitted(name[0], 62, .05, math.radians(2 * FOOT - 9) * middle)
        return out + arched(name[0], middle + size * .357, size)
    room, small = math.radians(2 * FOOT - 9), name[2:]
    size, rows = min(fitted(row, 46, .05, room * (middle - 20)) for row in name[:2]), (-38, 5) if small else (-24, 24)
    out += "".join(arched(row, middle + v + size * .357, size) for row, v in zip(name, rows))
    return out + "".join(arched(row, middle + 54, fitted(row, 27, .03, room * middle), .03) for row in small)


def tinted(slug):
    """A republic's quilt block, in cream on the ribbon."""
    return quilts.BLOCKS[slug][1].replace(WHITE, "#F1DDBB")


def compose(slug, title, field, emblem, plants, blocks, motto, name, defs=""):
    """A seal: the sun, an emblem drawn as on a flag, and the wreath's two halves bound with ribbon."""
    tall = (58, 68, 80)[len(name) - 1]
    (left, front_l), (right, front_r) = (winding(side, tall) for side in blocks)
    mirror = '<g transform="scale(-1 1)">'
    # the sun comes up behind the ribbon, so its rays spread from low down
    burst = "".join(art.turned(f"{i * 360 / 44:.2f}", path("M0 0L-46 -900H46Z", "#E0AC47")) for i in range(44))
    sun = f'<clipPath id="disc"><circle r="418"/></clipPath>{dot(0, 0, 424, EDGE)}<g clip-path="url(#disc)">{dot(0, 0, 420, art.shade(field, .16))}<g transform="translate(0 330)">{burst}{dot(0, 0, 150, GOLD)}</g></g>'
    hub = (f'<g transform="scale(.93) translate({-flag.CX:g} {-flag.CY:g})"><clipPath id="inside"><circle cx="{flag.CX:g}" cy="{flag.CY:g}" r="272"/></clipPath>'
           f'<circle cx="{flag.CX:g}" cy="{flag.CY:g}" r="384" fill="{field}"/>{emblem}</g>')
    svg = f"""<?xml version="1.0" encoding="UTF-8"?>
<!-- SPDX-License-Identifier: GPL-3.0-or-later  branding/republic-seals.py -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">
  <title>{title}, before the sun, in a wreath bound with red ribbon</title>{defs and f"""
  <defs>{defs}</defs>"""}
  <g transform="translate({CX} {CY})">
  {sun}
  {hub}
  {left}{mirror}{right}</g>
  {branch(plants[0])}{mirror}{branch(plants[1])}</g>
  {front_l}{mirror}{front_r}</g>
  {foot(name, tall)}{said(motto[0], -1)}{said(motto[1], 1)}
  </g>
</svg>
"""
    src = os.path.join(flag.HERE, "src", f"seal-{slug}.svg")
    with open(src, "w", encoding="utf-8") as f:
        f.write(svg)
    subprocess.run(["rsvg-convert", "-w", str(W), src, "-o", os.path.join(flag.HERE, f"seal-{slug}.png")], check=True)


def seal(slug, place, what, field, draw=compose):
    left, right, motto = SEALS[slug]
    draw(slug, f"The seal of {place}: a gear round {what}", field, art.emblem(field, centres.CENTRES[slug]),
            (left, right), [turns(tinted(slug))] * 2, motto, (place.upper(),))


def turns(block):
    """The two narrow turns of ribbon above the motto."""
    return (122, .9, block), (88, 1.0, block)


# The ribbons of the party's seal and the services', drawn on a block like the quilts': a cog, chevrons and waves.
CREAM = "#F1DDBB"
COG = "".join(f'<g transform="rotate({a} 76 76)"><rect x="63" y="6" width="26" height="36" fill="{CREAM}"/></g>' for a in range(0, 360, 45)) + dot(76, 76, 54, CREAM) + dot(76, 76, 24, RED)
CHEVRONS = "".join(path(f"M6 {y}L76 {y - 52}L146 {y}V{y + 24}L76 {y - 28}L6 {y + 24}Z", CREAM) for y in (62, 104, 146 - 18))
WAVES = "".join(line(f"M8 {y}q17 -30 34 0t34 0t34 0t34 0", CREAM, 15) for y in (38, 78, 118))


def national(draw=compose):
    """The seals of the union, the party and the services, in the republics' frame."""
    wheat = grain("#F2C04C", "#C48A2C")
    laurel = spray("#86A262", "#5D7C45", round_fruit(8, "#3F4A6B", "#2A3350", "#C9D2EA", ((-9, -12), (9, -12))), long=84, wide=17)
    oak = spray("#8C9A48", "#657332", round_fruit(17, "#A9743C", "#7A4E24", "#E8C99A", ((-14, -14), (15, -18))))
    # the country's name, by vote, 1 Jan 2027: the Union of American Socialist Republics
    # a turn of ribbon for each republic, as the USSR's emblem had; seven on each side, east to the right
    west = ("hawaii", "alaska", "cascadia", "pacifica", "vermilion", "greater-texas", "great-plains")
    east = ("puerto-rico", "greater-florida", "new-dixie", "appalachia", "mid-atlantic", "new-england", "great-lakes")
    many = [[(150 - 12.2 * i, .72 + .025 * i, tinted(x)) for i, x in enumerate(side)] for side in (west, east)]
    draw("national", "The seal of the Union of American Socialist Republics: a gear round a red star, and a gold star in a ring", flag.BLACK, centres.stars(),
            (wheat, corn), many, (EN, ES), ("UNION OF AMERICAN", "SOCIALIST REPUBLICS", " ".join(FR)))
    # owner's decision, 31 Dec 2026: the party's name keeps its apostrophe
    defs, tools = centres.party()
    draw("party", "The party's seal: a gear round a hammer, a sickle and a sword", flag.BLACK, tools,
            (wheat, wheat), [turns(COG)] * 2, ALONE, ("WORKERS\u2019 PARTY", "OF AMERICA"), defs)
    # the soldier's laurel and the farmer's wheat; the oak of the old navy's hulls and the pine of its masts
    draw("army", "The Army's seal: a gear round a star in a ring on crossed swords", flag.OLIVE, centres.service(flag.OLIVE, centres.swords()),
            (laurel, wheat), [turns(CHEVRONS)] * 2, ALONE, ("ARMY",))
    draw("navy", "The Navy's seal: a gear round a star in a ring on an anchor", flag.NAVY, centres.service(flag.NAVY, centres.anchor()),
            (oak, conifer("#6C9A66", "#46714A")), [turns(WAVES)] * 2, ALONE, ("NAVY",))


def main(draw=compose):
    """Every seal, by <draw>; plain-marks.py has one of its own."""
    for republic in art.REPUBLICS:
        seal(*republic, draw)
    national(draw)


if __name__ == "__main__":
    main()
