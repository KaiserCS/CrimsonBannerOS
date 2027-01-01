# SPDX-License-Identifier: GPL-3.0-or-later
"""A quilt block for each of the fourteen republics, simplified from a traditional pattern or drawn in that manner.
Patchwork is to them what embroidery was to the Byelorussian SSR, whose flag of 1951 carried a band of it. The flags
(republic-flags-scenic.py) have the blocks woven into their red stripes, and the seals (republic-seals.py) into their
ribbon. Adopted by vote, 1 Jan 2027 (README.md).
"""
import importlib
import math

flag = importlib.import_module("flag-concept")
art = importlib.import_module("republic-flags")
RED, WHITE = flag.RED, flag.WHITE
SIZE = 152                          # one block, as drawn
WOVEN = "#780000"                   # the flag's red in shadow: a pattern in the weave, not a second colour


def patches(*rows):
    """A block from a grid: # is a whole patch, and a b c d are half patches with the square corner at the lower left,
    lower right, upper left and upper right."""
    h, w, out = SIZE / len(rows), SIZE / len(rows[0]), ""
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            x, y = i * w, j * h
            p = {"#": "1234", "a": "143", "b": "243", "c": "123", "d": "124"}.get(ch)
            if p:
                at = {"1": (x, y), "2": (x + w, y), "3": (x, y + h), "4": (x + w, y + h)}
                out += "M" + "L".join(f"{at[k][0]:.1f} {at[k][1]:.1f}" for k in (p if ch != "#" else "1243")) + "Z"
    return art.path(out, WHITE, f' stroke="{WHITE}" stroke-width=".6"')


def bars(*boxes):
    """A block from bars, each x, y, width and height in twelfths."""
    k = SIZE / 12
    return "".join(f'<rect x="{x * k:.1f}" y="{y * k:.1f}" width="{w * k:.1f}" height="{h * k:.1f}" fill="{WHITE}"/>' for x, y, w, h in boxes)


def diamonds(*sizes):
    """Diamonds one in another, white and red by turns."""
    m = SIZE / 2
    return "".join(art.path(f"M{m} {m - r * m:.1f}L{m + r * m:.1f} {m}L{m} {m + r * m:.1f}L{m - r * m:.1f} {m}Z", RED if i % 2 else WHITE)
                   for i, r in enumerate(sizes))


def around(n, d, start=0.0, fill=WHITE):
    """A shape drawn upwards from (0, 0), n times round the block's middle."""
    m = SIZE / 2
    return f'<g transform="translate({m:g} {m:g})">' + "".join(
        art.turned(f"{start + 360 * i / n:g}", art.path(d, fill)) for i in range(n)) + "</g>"


def palm_leaf():
    """Four fronds from the corners' middle, each cut into blades."""
    frond = "M0 -6L-6 -20L-34 -26L-12 -36L-40 -52L-12 -52L-30 -76L-5 -64L0 -104L5 -64L30 -76L12 -52L40 -52L12 -36L34 -26L6 -20Z"
    return around(4, frond, 45)


def lone_star():
    """Eight points, each of four diamonds."""
    a = math.radians(22.5)
    long, wide = 21.5 * math.cos(a), 21.5 * math.sin(a)
    one = lambda x, y: f"M{x:.1f} {y:.1f}l{wide - 1.4:.1f} {-long:.1f}l{-wide + 1.4:.1f} {-long:.1f}l{-wide + 1.4:.1f} {long:.1f}Z"
    return around(8, one(0, -1) + one(wide, -long - 1) + one(-wide, -long - 1) + one(0, -2 * long - 1))


def wandering_foot():
    """Four tracks of three curved toes, out to the corners."""
    toe = "M0 -12C-12 -40 -12 -66 0 -98C12 -66 12 -40 0 -12Z"
    side = "M-4 -14C-28 -28 -40 -48 -38 -78C-20 -64 -9 -44 -4 -14Z"
    return around(4, toe + side + "M4 -14C28 -28 40 -48 38 -78C20 -64 9 -44 4 -14Z", 45) + diamonds(.16)


def ulu():
    """Breadfruit leaves and fruit, cut eightfold from one folded cloth."""
    leaf = ("M0 -10C-7 -22 -8 -28 -7 -34C-16 -32 -22 -36 -24 -44C-16 -46 -11 -46 -8 -48C-17 -50 -22 -56 -22 -64C-14 -64 -9 -62 -6 -62"
            "C-9 -70 -6 -80 0 -88C6 -80 9 -70 6 -62C9 -62 14 -64 22 -64C22 -56 17 -50 8 -48C11 -46 16 -46 24 -44C22 -36 16 -32 7 -34C8 -28 7 -22 0 -10Z")
    fruit = "M-3 -14L-3 -52C-16 -56 -16 -80 0 -82C16 -80 16 -56 3 -52L3 -14Z"
    return around(4, leaf) + around(4, fruit, 45) + around(4, "M-1.5 -14L0 -84L1.5 -14Z", 0, RED) + art.dot(SIZE / 2, SIZE / 2, 15, WHITE)


def lace_flower():
    """A flower in a ring of loops, as the island's lacemakers take theirs from its plants."""
    m = SIZE / 2
    loops = "".join(f'<circle cx="{m + 64 * math.cos(math.radians(a)):.1f}" cy="{m + 64 * math.sin(math.radians(a)):.1f}" r="10" '
                    f'fill="none" stroke="{WHITE}" stroke-width="4.5"/>' for a in range(0, 360, 24))
    return (loops + f'<circle cx="{m}" cy="{m}" r="50" fill="none" stroke="{WHITE}" stroke-width="5"/>'
            + around(5, "M0 -8C-26 -16 -24 -44 0 -42C24 -44 26 -16 0 -8Z") + art.dot(m, m, 9, RED) + art.dot(m, m, 5, WHITE))


# How sure each block's tie to its republic is (looked up on 31 Dec 2026; quilters should confirm them before any use):
#   documented: Diamond in the Square (Lancaster County's Amish), Housetop (Gee's Bend), Lone Star (Texas's favourite),
#     Windmill (Kansas), Palm Leaf (Florida, in print by 1933), Wandering Foot (carried on the Oregon Trail), 'ulu
#     (by custom a Hawaiian quilter's first pattern), flowers in lace (Puerto Rico), the Wrench (so named in the Ohio
#     Farmer in 1896, says Cuesta Benberry in Quilters' Journal 22; known all over as Churn Dash or Monkey Wrench)
#   listed in the region, and common elsewhere: Log Cabin (West Virginia), Broken Dishes (Arizona)
#   chosen for the name only: Pine Tree, Bear's Paw, Flying Geese
# Left out on purpose: Seminole patchwork, the Inupiat's qupak trim and star quilts of the Plains nations. They belong to
# living peoples and families, who would have to offer them.
BLOCKS = {
    "new-england": ("Pine Tree", patches("..ba..", ".b##a.", "..ba..", ".b##a.", "b####a", "..##..")),
    "mid-atlantic": ("Diamond in a Square", bars((0, 0, 12, 1.2), (0, 10.8, 12, 1.2), (0, 0, 1.2, 12), (10.8, 0, 1.2, 12)) + diamonds(.72, .36)),
    "new-dixie": ("Housetop", bars((0, 0, 12, 1.6), (0, 10.4, 12, 1.6), (0, 0, 1.6, 12), (10.4, 0, 1.6, 12), (2.9, 2.9, 6.2, 1.4),
                                   (2.9, 7.7, 6.2, 1.4), (2.9, 2.9, 1.4, 6.2), (7.7, 2.9, 1.4, 6.2), (5.3, 5.3, 1.4, 1.4))),
    "appalachia": ("Log Cabin", bars((0, 0, 1.6, 12), (0, 0, 10.4, 1.6), (2.4, 2.4, 1.4, 8), (2.4, 2.4, 6.4, 1.4), (4.6, 4.6, 2.8, 2.8),
                                     (8.2, 4.6, .8, 4.4), (4.6, 8.2, 4.4, .8), (10.6, 2.4, .8, 9), (2.4, 10.6, 9, .8))),
    "greater-florida": ("Palm Leaf", palm_leaf()),
    "great-lakes": ("The Wrench", patches("b.a", "...", "d.c") + bars((4, 2, 4, 2), (4, 8, 4, 2), (2, 4, 2, 4), (8, 4, 2, 4))),
    "great-plains": ("Windmill", patches("ac", "bd")),
    "greater-texas": ("Lone Star", lone_star()),
    "vermilion": ("Broken Dishes", patches("dcab", "bacd", "abdc", "cdba")),
    "cascadia": ("Wandering Foot", wandering_foot()),
    "pacifica": ("Bear's Paw", patches("#bb.aa#", "b##.##a", "b##.##a", "...#...", "d##.##c", "d##.##c", "#dd.cc#")),
    "alaska": ("Flying Geese", patches("ba", "ba", "ba", "ba")),
    "hawaii": ("\u02BBulu, the breadfruit", ulu()),
    "puerto-rico": ("a flower, as in mundillo lace", lace_flower()),
}


def border(slug, colour=WOVEN, across=16, size=92):
    """A republic's block along the middle of both red stripes, in the red's own shade."""
    block, pitch = BLOCKS[slug][1].replace(WHITE, colour), flag.W / across
    row = "".join(f'<use href="#block" x="{(pitch * (i + .5) - size / 2) * SIZE / size:.2f}"/>' for i in range(across))
    inset = (flag.RED_BAND - size) / 2
    return f'<defs><g id="block">{block}</g></defs>' + "".join(
        f'<g transform="translate(0 {y:g}) scale({size / SIZE:.5f})">{row}</g>' for y in (inset, flag.H - flag.RED_BAND + inset))
