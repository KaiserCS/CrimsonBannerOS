# SPDX-License-Identifier: GPL-3.0-or-later
"""The party's hammer, sickle and sword, for its flag and the Army's (gear-centres.py). Flat shapes only, with clear
gaps between them, so they can be printed, cut or stitched.
"""
import math

GAP = 15                           # the clear space between one shape and the next


def poly(pts):
    return "M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in pts) + "Z"


def turned(x, y, deg, pts):
    """Points drawn along a handle, set at a place and an angle."""
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return poly([(x + u * c - v * s, y + u * s + v * c) for u, v in pts])


def sword(tip, guard, end, w, reach, grip):
    """A sword standing on its pommel: a blade <w> and a guard <reach> to each side of the middle."""
    return (poly([(500, tip), (500 + w, tip + 5 * w), (500 + w, guard), (500 - w, guard), (500 - w, tip + 5 * w)])
            + poly([(500 - reach, guard - 14), (500 + reach, guard - 14), (500 + reach - 16, guard + 24),
                    (500 - reach + 16, guard + 24)])
            + poly([(500 - grip, guard), (500 + grip, guard), (500 + grip, end - 20), (500 - grip, end - 20)])
            + poly([(500 - 1.1 * w, end - 52), (500 + 1.1 * w, end - 52), (500 + 1.8 * w, end - 26),
                    (500 + 1.1 * w, end), (500 - 1.1 * w, end), (500 - 1.8 * w, end - 26)]))


def mask(name, *cuts):
    """All of the picture but <cuts>, each with the gap round it."""
    return (f'<mask id="{name}" maskUnits="userSpaceOnUse" x="0" y="0" width="1000" height="1000">'
            '<rect width="1000" height="1000" fill="#FFFFFF"/>' + "".join(cuts) + "</mask>")


def cut(d, gap=GAP):
    return f'<path d="{d}" fill="#000000" stroke="#000000" stroke-width="{2 * gap + 6}" stroke-linejoin="round"/>'


CROSSED_HAMMER = (turned(500, 650, 45, [(-345, -31), (335, -31), (335, 31), (-345, 31)])
                  + turned(500, 650, 45, [(-400, -128), (-268, -128), (-268, 118), (-400, 118)]))
CROSSED_SICKLE = (turned(500, 650, 135, [(-215, -31), (335, -31), (335, 31), (-215, 31)])
                  + "M598 138C780 128 902 268 898 426C894 572 800 660 676 650L610 584L674 520"
                  "C744 536 796 492 798 414C800 300 720 196 598 138Z")
