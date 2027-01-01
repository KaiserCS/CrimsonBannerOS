#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The fourteen republics' flags: the national flag's stripes, gear and ringed star, and each
republic's emblem (gear-centres.py), with its country drawn across the field in quiet shades of the field's own
colour, lit as the country inside the gear is, and its quilt block (republic-quilts.py) woven into the red stripes.
Only Texas has lettering.
Adopted by vote, 1 Jan 2027 (README.md).

    python3 branding/republic-flags-scenic.py

Writes branding/src/flag-scenic-*.svg and, with rsvg-convert (librsvg), a PNG of each to branding/.
"""
import importlib
import math
import random

flag = importlib.import_module("flag-concept")
art = importlib.import_module("republic-flags")
quilts = importlib.import_module("republic-quilts")
centres = importlib.import_module("gear-centres")
path, line, star, shade = art.path, art.line, art.star, art.shade
W, H = flag.W, flag.H
TOP = flag.RED_BAND + flag.WHITE_BAND       # the field runs from TOP to FOOT
FOOT = H - TOP


def put(body, x, y, scale=1.0, turn=0):
    return f'<g transform="translate({x} {y}) rotate({turn}) scale({scale})">{body}</g>'


def box(x, y, w, h, fill):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{fill}"/>'


def poly(pts, fill):
    return path("M" + "L".join(f"{x:.0f} {y:.0f}" for x, y in pts) + "Z", fill)


def level(y):
    """Where a height inside the gear (gear-centres.py) falls on the flag, so that rays and horizons meet across it."""
    return round(flag.CY + .95 * (y + 6))


def rays(x, y, n, fill, reach=2300, start=0.0, share=0.5):
    """n rays from a point, each <share> of its space."""
    step, out = 2 * math.pi / n, []
    for i in range(n):
        a, b = start + i * step, start + (i + share) * step
        out.append(poly([(x, y), (x + reach * math.cos(a), y + reach * math.sin(a)),
                         (x + reach * math.cos(b), y + reach * math.sin(b))], fill))
    return "".join(out)


def hills(y, rise, seed, fill, step=160, sharp=False):
    """A line of hills right across, rounded or sharp, the same every time."""
    rnd = random.Random(seed)
    pts = [(x, y - (rise if (i % 2) else 0) * rnd.uniform(0.55, 1)) for i, x in enumerate(range(-200, W + 400, step))]
    if sharp:
        return poly(pts + [(W + 400, H), (-200, H)], fill)
    d = f"M{pts[0][0]} {pts[0][1]:.0f}"
    for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
        m = (x1 + x2) / 2
        d += f"C{m:.0f} {y1:.0f} {m:.0f} {y2:.0f} {x2} {y2:.0f}"
    return path(d + f"V{H}H-200Z", fill)


def swell(y, fill, crest, shift=0):
    """Water with an even wave along it, as the water inside the gears has."""
    d = f"M{W / 2 - 1080 + shift} {y}q30 -19 60 0" + "t60 0" * 36
    return path(d + f"V{H}H{W / 2 - 1080 + shift}Z", fill) + line(d, crest, 7)


def firs(y, seed, fill, size=1.0, gap=50):
    """A row of firs on rolling ground."""
    rnd, out, x = random.Random(seed), [], -30
    shape = "M0 -150L30 -98H17L46 -52H26L58 0H-58L-26 -52H-46L-17 -98H-30Z"
    while x < W + 60:
        out.append(put(path(shape, fill), round(x), round(y + rnd.uniform(-14, 14)), round(size * rnd.uniform(.75, 1.25), 2)))
        x += gap * size * rnd.uniform(.7, 1.2)
    return "".join(out) + hills(round(y - 76 * size), 12 * size, seed, fill, 90)


# Each scene is given its shades, from the nearest the field to the lightest, and fills the field behind the gear.

def new_england(a, b, c, d):
    return (hills(790, 90, 3, a, 210) + firs(850, 5, b, .8) + firs(900, 12, c, 1.7, 62)
            + swell(930, a, d) + swell(968, a, c, 30))


def new_dixie(a, b, c, d):
    oak = (path("M-26 0Q-8 -30 -12 -66L-70 -104L-60 -114L-6 -88L0 -120L14 -88L66 -116L76 -104L14 -62Q12 -30 30 0Z", c)
           + "".join(art.oval(x, y, rx, ry, c) for x, y, rx, ry in ((-92, -116, 62, 34), (88, -118, 64, 34), (-40, -150, 66, 38),
                                                                   (44, -152, 66, 38), (0, -176, 54, 30)))
           + line("M-120 -92V-58M-96 -88V-46M-70 -96V-60M66 -96V-56M94 -90V-48M120 -94V-62", c, 6))
    return (rays(960, level(0), 40, a) + hills(780, 50, 8, b, 220) + put(oak, 270, 890, 1.9) + put(oak, 1650, 890, 1.9)
            + swell(900, a, d) + swell(938, a, c, 30) + swell(976, a, c))


def appalachia(a, b, c, d):
    return hills(560, 130, 20, a, 250) + hills(680, 120, 21, b, 230) + hills(800, 110, 22, c, 210) + firs(950, 9, a, .9)


def vermilion(a, b, c, d):
    """A canyon's rim, stepping down on both sides, under the rays of the sun."""
    sky, y = "", level(76)
    for i in range(0, 13, 2):
        one, two = (math.pi * (1 + k / 13) for k in (i, i + 1))
        sky += poly([(960, y), (960 + 2000 * math.cos(one), y + 2000 * math.sin(one)),
                     (960 + 2000 * math.cos(two), y + 2000 * math.sin(two))], shade(a, .08, flag.RED))
    far = [(0, y), (250, y), (275, 765), (470, 765), (500, 840), (960, 840)]
    near = [(0, 840), (330, 840), (365, 910), (960, 910)]
    rim = lambda pts, fill: poly(pts + [(W - x, y) for x, y in reversed(pts)] + [(W, H), (0, H)], fill)
    return sky + rim(far, b) + rim(near, c)


def cascadia(a, b, c, d):
    return (hills(640, 260, 41, a, 250, True) + hills(780, 190, 46, b, 230, True) + firs(880, 43, c, 1.15, 56)
            + swell(930, a, d) + swell(968, a, c, 30))


def great_plains(a, b, c, d):
    y = level(74)                   # the same horizon as inside the gear
    rows = "".join(poly([(960 + (x - 960) * .07, y), (960 + (x + 75 - 960) * .07, y), (x + 75, H), (x, H)], c)
                   for x in range(-5200, 7200, 150))
    return rays(960, y, 36, a) + box(0, y, W, H, b) + rows


def great_lakes(a, b, c, d):
    """Mills with their stacks smoking, on a lake's shore."""
    out = rays(960, level(120), 44, a)
    for x, tall in ((90, 330), (190, 400), (290, 300), (1560, 400), (1660, 320), (1790, 420)):
        top = 860 - tall
        out += path(f"M{x} {top}H{x + 44}L{x + 56} 870H{x - 12}Z", c) + box(x - 5, top - 10, 54, 16, c)
        out += "".join(art.oval(x + 30 + i * 46, top - 40 - i * 26, 34 + i * 13, 20 + i * 6, b, -20) for i in range(4))
    roofs = "".join(path(f"M{x} 870V730L{x + 92} 680V870Z", b) for side in (-20, 1480) for x in range(side, side + 460, 92))
    return out + roofs + box(0, 860, W, 400, b) + "".join(swell(892 + 38 * i, a, s, 30 * (i % 2)) for i, s in enumerate((d, c, c)))


def greater_florida(a, b, c, d):
    return rays(960, level(-20), 40, a) + swell(852, b, d) + swell(890, b, d, 30) + swell(928, b, c) + swell(966, b, c, 30)


def greater_texas(a, b, c, d):
    derrick = line("M-60 0L-16 -300H16L60 0M-50 -70L40 -140M50 -70L-40 -140M-38 -150L28 -220M38 -150L-28 -220M-26 -230L16 -300", c, 12)
    return (rays(960, level(0), 30, a) + "".join(put(derrick, x, 870, k) for x, k in ((170, 1.5), (410, 1.0), (1510, 1.0), (1750, 1.5)))
            + hills(860, 46, 62, b, 270) + hills(940, 40, 63, a, 240))


def pacifica(a, b, c, d):
    return (rays(960, level(0), 36, a) + hills(700, 210, 71, b, 230, True) + hills(780, 150, 72, c, 190, True)
            + swell(892, a, d) + swell(930, a, c, 30) + swell(968, a, c))


def alaska(a, b, c, d):
    def ribbon(y, tall, phase, fill):
        xs = range(-60, W + 120, 30)
        bend = lambda x, k: 60 * math.sin(x / 250 + phase) + 24 * math.sin(x / 97 + phase * k)
        return poly([(x, y + bend(x, 2)) for x in xs] + [(x, y + tall + bend(x, 3)) for x in reversed(xs)], fill)
    green = "#4FBF94"
    return (ribbon(290, 90, 1, shade(a, .10, green)) + ribbon(400, 120, 2.6, shade(a, .18, green)) + ribbon(540, 70, 4.4, shade(a, .12, green))
            + hills(850, 190, 81, b, 210, True) + hills(910, 150, 84, c, 170, True) + firs(985, 88, a, .7))


def hawaii(a, b, c, d):
    tall = (FOOT - TOP) / 8
    teeth = "".join(poly([(x, TOP), (x + 48, TOP), (x + 24, TOP + 50)], c) + poly([(x, FOOT), (x + 48, FOOT), (x + 24, FOOT - 50)], c)
                    for x in range(0, W, 48))
    return ("".join(box(0, round(TOP + tall * i), W, round(tall), a) for i in range(0, 8, 2))
            + poly([(-60, 960), (760, 420), (1160, 420), (W + 60, 960), (W + 60, H), (-60, H)], b) + swell(880, a, d) + swell(918, a, c, 30) + teeth)


def puerto_rico(a, b, c, d):
    bands = "".join(path(f"M-20 {y}C420 {y - 70} 820 {y + 70} 1240 {y}S1760 {y - 60} 1940 {y}V{y + 160}C1760 {y + 100} 1660 {y + 160} 1240 {y + 160}"
                         f"S420 {y + 90} -20 {y + 160}Z", a) for y in range(TOP, FOOT + 100, 320))
    return bands + poly([(0, TOP - 40), (690, 600), (0, FOOT + 40)], b) + star(235, 612, 150, c)


def mid_atlantic(a, b, c, d):
    """A city's towers behind a suspension bridge over the harbour."""
    rnd, city, x = random.Random(14), "", -20
    while x < W + 20:
        wide, tall = rnd.choice((54, 66, 80)), rnd.uniform(120, 330)
        city += box(x, round(850 - tall), wide, H, a)
        if tall > 270:
            city += box(round(x + wide / 2 - 4), round(850 - tall - 60), 8, 60, a)
        x += wide + rnd.choice((0, 0, 12))

    def cable(x):
        """Its height: a curve between the towers at 340 and 1580, and a slope outside them."""
        if 340 <= x <= 1580:
            return 360 + 380 * (1 - ((x - 960) / 620) ** 2)
        return 360 + 420 * min(abs(x - 340), abs(x - 1580)) / 400

    wires = "".join(line(f"M{x} {cable(x):.0f}V800", b, 4) for x in range(-20, W + 21, 40))
    span = line("M" + "L".join(f"{x} {cable(x):.0f}" for x in range(-20, W + 21, 20)), c, 12)
    tower = (path("M-62 -480H62V0H-62ZM-42 -400V-90H-8V-400Q-25 -440 -42 -400ZM8 -400V-90H42V-400Q25 -440 8 -400Z", c,
                  ' fill-rule="evenodd"') + box(-72, -496, 144, 22, c))
    return (city + wires + span + put(tower, 340, 840) + put(tower, 1580, 840) + box(0, 792, W, 26, c)
            + swell(892, a, d) + swell(930, a, c, 30) + swell(968, a, c))


# What each field's shades lean towards: the light inside its gear.
LIGHT = {"new-england": "#8FC0B0", "mid-atlantic": "#B4C2D0", "new-dixie": "#D3B8E0", "appalachia": "#9DB1C4", "cascadia": "#8FC4D2",
         "great-lakes": "#A4C0D0", "greater-florida": "#8FDDD2", "greater-texas": "#A9BBE6", "pacifica": "#B3B0E6", "alaska": "#93B4E0",
         "hawaii": "#8CCBDC", "puerto-rico": "#B5D08A"}
WARM = "#F4E6C4"                    # the rest: Heartland's fields and Vermilion's rock

SCENES = {
    "new-england": new_england,
    "new-dixie": new_dixie,
    "appalachia": appalachia,
    "vermilion": vermilion,
    "cascadia": cascadia,
    "great-plains": great_plains,
    "great-lakes": great_lakes,
    "greater-florida": greater_florida,
    "greater-texas": greater_texas,
    "pacifica": pacifica,
    "alaska": alaska,
    "hawaii": hawaii,
    "puerto-rico": puerto_rico,
    "mid-atlantic": mid_atlantic,
}


def main():
    defs = (f'<clipPath id="inside"><circle cx="{flag.CX:g}" cy="{flag.CY:g}" r="272"/></clipPath>'
            f'<clipPath id="field"><rect y="{TOP}" width="{W}" height="{FOOT - TOP}"/></clipPath>')
    for slug, place, what, field in art.REPUBLICS:
        scene = SCENES[slug]
        shades = [shade(field, k, LIGHT.get(slug, WARM)) for k in (.065, .12, .185, .32)]
        quiet = (f'<g clip-path="url(#field)">{scene(*shades)}</g>\n  '
                 f'<circle cx="{flag.CX:g}" cy="{flag.CY:g}" r="300" fill="{field}"/>\n  ')
        flag.draw(f"flag-scenic-{slug}", f"The flag of {place}: a gear round {what}, over a quiet landscape",
                  quilts.border(slug) + quiet + art.emblem(field, centres.CENTRES[slug]), defs, field, "republic-flags-scenic.py")


if __name__ == "__main__":
    main()
