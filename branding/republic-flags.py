# SPDX-License-Identifier: GPL-3.0-or-later
"""The symbols of fourteen American socialist republics, with the shapes the other scripts share. gear-centres.py sets
each in its country, for the flags (republic-flags-scenic.py) and the seals (republic-seals.py). Adopted by vote, 1 Jan 2027 (README.md).

Every republic has an emblem of its own inside the national flag's gear, with the star in its ring set on the gear's
top, on a field subdued to sit beside the national flag's black.

Needs fontTools and Noto Sans (SIL Open Font License) for the lettering, which is drawn as outlines.
"""
import importlib
import math
import random

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTFont

flag = importlib.import_module("flag-concept")
RED, WHITE, GOLD = flag.RED, flag.WHITE, flag.GOLD
GLOW, AMBER = "#FFE9AE", "#C48A2C"  # gold in light and in shadow

# Every symbol is drawn round (0, 0), inside a circle of 270, and is given its flag's field colour.
FONT = TTFont("/usr/share/fonts/noto/NotoSans-Black.ttf")
NARROW = 0.84                       # the lettering is drawn a little narrower than the font


def words(text, x, y, size, colour, space=0.0, anchor=0.5):
    """Lettering as outlines, <anchor> of its width before x."""
    glyphs, cmap, k = FONT.getGlyphSet(), FONT.getBestCmap(), size / FONT["head"].unitsPerEm
    out, at = [], 0
    for ch in text:
        g = glyphs[cmap[ord(ch)]]
        pen = SVGPathPen(glyphs, lambda v: f"{v:.0f}")
        g.draw(pen)
        out.append(f'<path transform="translate({at:.0f} 0)" d="{pen.getCommands()}"/>')
        at += g.width + space * 1000
    return (f'<g fill="{colour}" transform="translate({x - (at - space * 1000) * k * NARROW * anchor:.1f} {y}) '
            f'scale({k * NARROW:.4f} {-k:.4f})">{"".join(out)}</g>')


def path(d, fill, extra=""):
    return f'<path d="{d}" fill="{fill}"{extra}/>'


def line(d, colour, w):
    return (f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="{w}" stroke-linecap="round" '
            'stroke-linejoin="round"/>')


def dot(x, y, r, fill):
    return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{fill}"/>'


def oval(x, y, rx, ry, fill, turn=0):
    return f'<ellipse cx="{x}" cy="{y}" rx="{rx}" ry="{ry}" fill="{fill}" transform="rotate({turn} {x} {y})"/>'


def star(x, y, r, fill):
    k = math.sin(math.radians(18)) / math.sin(math.radians(54))
    pts = [(x + (r * k if i % 2 else r) * math.sin(math.pi * i / 5),
            y - (r * k if i % 2 else r) * math.cos(math.pi * i / 5)) for i in range(10)]
    return path("M" + "L".join(f"{a:.1f} {b:.1f}" for a, b in pts) + "Z", fill)


def poly(pts, fill, extra=""):
    return path("M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in pts) + "Z", fill, extra)


def pole(r, deg, x=0, y=0):
    a = math.radians(deg)
    return x + r * math.sin(a), y - r * math.cos(a)


def facet_star(x, y, r, light, dark, turn=0):
    """A star in relief: every point has a lit side and a shaded one."""
    k, out = math.sin(math.radians(18)) / math.sin(math.radians(54)), ""
    for i in range(5):
        tip = pole(r, 72 * i + turn, x, y)
        for s in (-1, 1):
            out += poly([(x, y), tip, pole(r * k, 72 * i + turn + 36 * s, x, y)], light if s < 0 else dark)
    return out


def shade(colour, amount, towards="#F4E6C4"):
    """A colour moved a little towards another."""
    a, b = ([int(c[i:i + 2], 16) for i in (1, 3, 5)] for c in (colour, towards))
    return "#" + "".join(f"{round(x + (y - x) * amount):02X}" for x, y in zip(a, b))


def mirrored(body):
    return body + f'<g transform="scale(-1 1)">{body}</g>'


def turned(deg, body, x=0, y=0):
    return f'<g transform="rotate({deg} {x} {y})">{body}</g>'


def wave(y, colour, w=11, rise=22, step=45):
    return line(f"M{-7 * step} {y}q{step / 2:g} {-rise} {step} 0" + f"t{step} 0" * 13, colour, w)


def ladle(field):
    """A foundry's ladle pouring into five moulds, one for each of the republic's states."""
    hot, warm, glow = GOLD, "#E8862E", "#FFF1C2"
    body = "M-92 -84H88L68 66Q0 92 -68 66Z"
    pot = (path("M-112 -96H96V-72H-96Z", "#AAB4BC") + path(body, "#7E8992") + path("M14 -72H87L68 66Q40 78 14 80Z", "#59636B")
           + path("M-88 -72H-66L-50 72Q-60 70 -68 66Z", "#B8C1C8") + line("M-82 -18H80M-74 34H74", "#3F484F", 8)
           + "".join(dot(x, y, 4, "#C9D0D5") for y in (-18, 34) for x in (-56, -28, 28, 56))
           + dot(0, -2, 24, "#3F484F") + dot(0, -2, 13, "#AAB4BC"))
    hook = line("M134 -97V-300", field, 34) + line("M134 -97V-300", "#59636B", 20) + line("M129 -110V-300", "#8C979F", 5)
    stream = (path("M8 -116C-14 -112 -20 -92 -20 -60V126H20V-52C20 -70 26 -84 36 -92Z", warm)
              + path("M8 -112C-8 -106 -12 -88 -12 -60V126H10V-54C10 -74 16 -88 26 -98Z", hot) + path("M-7 -70V126H0V-70Z", glow))
    moulds = ""
    for x in range(-136, 137, 68):
        moulds += (path(f"M{x - 24} 124H{x + 24}L{x + 32} 204H{x - 32}Z", "#6B7780") + path(f"M{x + 2} 124H{x + 24}L{x + 32} 204H{x + 4}Z", "#4A545C")
                   + path(f"M{x - 24} 118H{x + 24}L{x + 26} 134H{x - 26}Z", warm) + path(f"M{x - 19} 118H{x + 19}L{x + 20} 126H{x - 20}Z", hot))
    sparks = "".join(path(f"M{x} {y}l5 -9l5 9l-5 9Z", c) for x, y, c in (
        (-54, 92, hot), (-42, 58, warm), (-76, 52, hot), (-94, 92, warm), (-38, 14, warm), (40, 90, hot), (60, 60, warm), (80, 96, warm)))
    return f'<g transform="translate(0 8)">{hook}<g transform="translate(134 -97) rotate(-40)">{pot}</g>{stream}{moulds}{sparks}</g>'


def vein(a, b, c, wide, colour):
    """A vein along the curve from a by b to c, tapering to nothing."""
    left, right = [], []
    for i in range(13):
        t = i / 12
        x, y = ((1 - t) ** 2 * a[k] + 2 * t * (1 - t) * b[k] + t * t * c[k] for k in (0, 1))
        dx, dy = (2 * (1 - t) * (b[k] - a[k]) + 2 * t * (c[k] - b[k]) for k in (0, 1))
        r = wide * (1 - t) / 2 / math.hypot(dx, dy)
        left.append((x - dy * r, y + dx * r))
        right.append((x + dy * r, y - dx * r))
    return path("M" + "L".join(f"{x:.1f} {y:.1f}" for x, y in left + right[::-1]) + "Z", colour)


def kalo_leaf(field, name, light, dark, shade, ribs):
    """One leaf, lit from the left: its two halves, a shadow under every vein, the veins and their branches."""
    half = "M0 -92C40 -190 128 -216 168 -158C186 -128 182 -100 190 -70C196 -34 178 -10 172 24C160 70 126 96 104 130C72 168 34 196 0 230Z"
    whole = path(half, dark) + f'<g transform="scale(-1 1)">{path(half, light)}</g>'
    edge = line(half[:-1], field, 20)
    out = ""
    for (bx, by), (cx, cy) in (((50, -128), (112, -196)), ((90, -106), (180, -128)), ((100, -62), (192, -48)),
                               ((88, -10), (166, 44)), ((50, 40), (98, 140))):
        a, b, c = (0, -76), (bx, by), (cx, cy)
        out += line(f"M0 -66Q{bx} {by + 13} {cx} {cy + 13}", shade, 15) + vein(a, b, c, 11, ribs)
        for t in (.42, .62, .8):
            x, y = ((1 - t) ** 2 * a[k] + 2 * t * (1 - t) * b[k] + t * t * c[k] for k in (0, 1))
            n = 46 * (1.15 - t)
            out += vein((x, y), (x + n * .7, y + n * .15), (x + n, y + n * .9), 4.5, ribs)
    return (f'<clipPath id="{name}"><path d="{half}"/><path transform="scale(-1 1)" d="{half}"/></clipPath>' + mirrored(edge) + whole
            + f'<g clip-path="url(#{name})">{mirrored(out)}{line("M8 -70V220", shade, 12)}{vein((0, -80), (0, 70), (0, 224), 15, ribs)}'
            + mirrored(line(half[:-1], ribs, 5)) + "</g>" + dot(0, -76, 13, "#7A2A3A") + dot(0, -76, 6, ribs))


def kalo_plant(field):
    """The whole kalo plant: three leaves on their stalks, and the corm that is eaten."""
    near = ("#7DB766", "#5D9A52", "#47803F", "#D3E8AE")
    far = ("#5B9153", "#467A45", "#356236", "#A3C98A")
    ways = ("M-12 172C-34 112 -140 104 -172 -28", "M12 172C34 112 140 104 172 -28", "M0 172V-60")
    stalks = "".join(line(d, "#6E3B4B", 18) + line(d, "#A5657A", 5) for d in ways)
    roots = "".join(vein(a, b, c, 9, "#B8937C") for a, b, c in (
        ((-38, 206), (-62, 214), (-84, 206)), ((-34, 222), (-54, 238), (-66, 240)), ((-14, 236), (-22, 254), (-34, 262)),
        ((38, 206), (62, 214), (84, 206)), ((34, 222), (54, 238), (66, 240)), ((14, 236), (22, 254), (34, 262)), ((0, 236), (2, 254), (-2, 266))))
    round_corm = "M0 150C-34 148 -56 168 -54 196C-52 226 -26 246 0 248C26 246 52 226 54 196C56 168 34 148 0 150Z"
    rings = "".join(line(f"M-70 {y}Q0 {y + 26} 70 {y}", "#5E4336", 4) for y in (164, 180, 196, 212))
    corm = (roots + f'<clipPath id="corm"><path d="{round_corm}"/></clipPath><g clip-path="url(#corm)">' + path(round_corm, "#94705C")
            + path("M20 140H80V260H-6C26 232 38 190 20 140Z", "#765546") + rings + line("M-36 176Q-42 196 -32 216", "#C19C84", 6) + "</g>")
    sides = "".join(f'<g transform="translate({x} 6) rotate({a}) scale(.47)">{kalo_leaf(field, name, *far)}</g>'
                    for x, a, name in ((-158, 20, "leaf-l"), (158, -20, "leaf-r")))
    return corm + stalks + sides + f'<g transform="translate(0 -78) scale(.72)">{kalo_leaf(field, "leaf-m", *near)}</g>'


def white_pine(field):
    """An old white pine: uneven boughs swept up at their ends, with the sky between them, on a bare trunk."""
    rnd = random.Random(4)

    def tuft(x, y, size, lean, fill):
        """A spray of needles, opening upwards."""
        pts = [(x - size * .9, y + size * .16)]
        for k in range(9):
            a = math.radians(-172 + 20.5 * k + lean)
            far = size * (1.05 if k % 2 else .7) * rnd.uniform(.9, 1.1)
            pts.append((x + far * math.cos(a), y + far * .74 * math.sin(a)))
        pts += [(x + size * .9, y + size * .16), (x, y + size * .3)]
        return path("M" + "L".join(f"{a:.1f} {b:.1f}" for a, b in pts) + "Z", fill)

    trunk = (path("M-4 -214H4L17 190C22 212 38 222 56 232C34 234 16 228 6 222C0 234 -10 234 -16 224C-26 232 -42 234 -58 232C-38 222 -22 212 -17 190Z", "#8A6446")
             + path("M1 -214H4L17 190C22 212 38 222 56 232C34 234 16 228 7 220Z", "#62432F")
             + line("M-8 130V176M-1 90V150M7 150V200M-9 30V70M5 -10V40M-3 184V212", "#4A3122", 3.5))
    # each bough: its side, where it leaves the trunk, how far it reaches and how much it rises
    boughs = ((-1, 128, 168, 22), (1, 104, 196, 30), (-1, 62, 202, 34), (1, 40, 150, 26), (-1, 2, 146, 30), (1, -22, 172, 36),
              (-1, -58, 158, 34), (1, -84, 112, 26), (-1, -112, 96, 24), (1, -138, 92, 24), (-1, -164, 58, 16), (1, -184, 44, 12))
    limbs = back = front = ""
    for side, y, reach, rise in boughs:
        limbs += vein((0, y + 16), (side * reach * .5, y + 12), (side * reach, y - rise), 15, "#6B4A34")
        n = max(2, round(reach / 30))
        light, dark = ("#79B06C", "#4F8752") if side < 0 else ("#5C9A5A", "#3C6E44")
        for k in range(n):
            t = (k + .75) / n
            x, h = side * reach * t, y + 10 - rise * t * t
            size = (34 + reach * .07) * (1 - .34 * abs(t - .55))
            back += tuft(x, h + 9, size * 1.06, side * 8, "#26492F")
            front += tuft(x, h, size, side * 8, dark) + tuft(x - 5, h - 4, size * .68, side * 8, light)
            if side < 0:
                front += tuft(x - 7, h - 5, size * .34, side * 8, "#B5D795")
    crown = tuft(0, -196, 30, 0, "#3C6E44") + tuft(-2, -208, 25, 0, "#5C9A5A") + tuft(-3, -222, 18, 0, "#8CBF79")
    return limbs + back + trunk + front + crown


def bear_paw(field):
    """The underside of a bear's forepaw, furred, padded and clawed, on the sun."""
    fur, tuft, pad, sheen = "#A06A3E", "#C9975F", "#21130F", "#553A30"

    def at(x, y, deg, body):
        return f'<g transform="translate({x} {y}) rotate({deg})">{body}</g>'

    def shaggy(x, y, rx, ry, turn=0):
        n = 2 * round((rx + ry) / 7)
        pts = [((rx + (7 if k % 2 else -2)) * math.cos(2 * math.pi * (k + (.45 if k % 2 else 0)) / n),
                (ry + (7 if k % 2 else -2)) * math.sin(2 * math.pi * (k + (.45 if k % 2 else 0)) / n)) for k in range(n)]
        return at(x, y, turn, path("M" + "L".join(f"{a:.1f} {b:.1f}" for a, b in pts) + "Z", fur))

    rays = "".join(turned(a, path("M-15 -210L0 -254L15 -210Z", GOLD)) for a in range(0, 360, 15))
    rays += "".join(turned(a + 7.5, path("M-9 -210L0 -234L9 -210Z", "#D98A2B")) for a in range(0, 360, 15))
    sun = rays + dot(0, 0, 208, "#D98A2B") + dot(0, 0, 200, GOLD) + dot(0, 0, 176, "#F9D06A")
    toes = ((-118, -14, -32), (-64, -58, -14), (0, -74, 0), (64, -58, 14), (118, -14, 32))
    claws = "".join(at(x, y, t, path("M-12 -42C-13 -70 -8 -92 3 -108C11 -90 13 -66 12 -42Z", "#4A2F22")
                           + path("M3 -108C11 -90 13 -66 12 -42H3C6 -66 6 -90 3 -108Z", "#2A1913")) for x, y, t in toes)
    coat = (shaggy(0, 78, 128, 86) + shaggy(0, 20, 104, 70) + "".join(shaggy(x, y, 37, 46, t) for x, y, t in toes))
    hairs = "".join(vein((r * math.cos(a), 78 + q * math.sin(a)), (r * 1.04 * math.cos(a), 80 + q * 1.06 * math.sin(a)),
                         (r * 1.12 * math.cos(a + .05), 82 + q * 1.16 * math.sin(a + .05)), 5, tuft)
                    for r, q in ((112, 70),) for a in (math.radians(k) for k in range(-16, 200, 12)))
    beans = "".join(at(x, y, t, oval(0, 0, 25, 33, pad) + path("M-15 4C-17 -14 -8 -26 2 -27C-6 -18 -9 -8 -8 6Z", sheen)
                           + line("M-10 18Q0 24 10 18", sheen, 3)) for x, y, t in toes)
    palm = (path("M-104 78C-106 30 -52 2 0 2C52 2 106 30 104 78C102 118 62 138 30 124C12 116 -12 116 -30 124C-62 138 -102 118 -104 78Z", pad)
            + path("M-88 74C-86 42 -48 18 -6 16C-44 28 -68 46 -74 80Z", sheen)
            + line("M-46 62Q-20 48 4 56M10 44Q40 42 62 62M-60 92Q-34 80 -12 90M18 84Q46 76 76 92", sheen, 4))
    return sun + f'<g transform="translate(0 6) scale(.93)">{claws + coat + hairs + palm + beans}</g>'


def tree_frog(field):
    """The coqui from above: barred legs, discs on its toes, mottled back and wide gold eyes."""
    light, dark, mark, glow = "#F8C94F", "#DB9A33", "#9A5F22", "#FFE9AE"

    def toes(x, y, *to):
        return "".join(line(f"M{x} {y}L{a} {b}", light, 9) + dot(a, b, 12, light) + dot(a - 3, b - 3, 4, glow) for a, b in to)

    def limb(d, wide):
        return line(d, dark, wide) + f'<g transform="translate(0 {-wide * .16:.1f})">{line(d, light, wide * .5)}</g>'

    arm = toes(146, -118, (108, -152), (132, -182), (166, -184), (192, -156)) + limb("M50 -62Q96 -58 124 -40Q140 -76 146 -116", 30)
    leg = (toes(168, 182, (184, 138), (212, 148), (226, 180), (212, 210), (180, 222)) + limb("M110 146Q140 168 168 182", 25) + limb("M150 54Q134 104 108 146", 35)
           + limb("M30 100Q92 84 150 54", 50))
    bars = line("M70 76L80 104M98 66L109 93M126 54L137 80M132 88L151 97M118 116L136 127M112 -58L107 -32M128 -78L148 -72", mark, 7)
    half = ("M0 -204C38 -204 68 -186 80 -152C88 -126 80 -104 70 -84C84 -44 84 10 70 54C58 100 32 134 0 140Z")
    body = (mirrored(line(half[:-1], field, 12)) + path(half, dark) + f'<g transform="scale(-1 1)">{path(half, light)}</g>')
    back = ("".join(oval(x, y, a, b, mark, t) for x, y, a, b, t in (
                (-40, -36, 9, 13, 20), (44, -24, 10, 14, -18), (-50, 18, 8, 12, 10), (52, 36, 8, 12, -14), (-30, 62, 9, 12, 16),
                (28, 82, 9, 11, -10), (-16, 104, 6, 8, 0)))
            + line("M-44 -84L-16 -58L0 -76L16 -58L44 -84", mark, 11)
            + line("M-26 4L0 26L26 4", mark, 9)
            + vein((-4, -112), (-4, 0), (0, 124), 6, glow) + line("M-10 -192Q-2 -196 2 -192M16 -190L20 -187M-20 -188L-24 -185", mark, 3.5))
    eye = (dot(60, -158, 30, field) + dot(60, -158, 25, dark) + dot(61, -159, 19, glow) + oval(62, -159, 14, 8, "#1B120C", -20) + dot(56, -165, 4, WHITE))
    return f'<g transform="translate(0 2) scale(.87)">{mirrored(arm + leg + bars)}{body}{back}{mirrored(eye)}</g>'


def miners_picks(field):
    """Two miners' picks, forged heads on ash handles, over old wooded mountains."""
    head = "M-122 -96Q-74 -176 -20 -190H20Q74 -176 122 -96Q62 -144 18 -148H-18Q-62 -144 -122 -96Z"
    pick = (path("M-11 -196H11L13 -60Q11 20 17 138Q0 146 -17 138Q-11 20 -13 -60Z", "#B98046")
            + path("M3 -196H11L13 -60Q11 20 17 138Q10 143 2 143Z", "#8A5A2E")
            + line("M-5 -120Q-8 -40 -6 40M-1 20Q-3 70 -6 120M6 -90Q4 -20 7 60", "#6F4522", 3)
            + line(head, field, 10) + path(head, "#AAB4BC")
            + path("M-122 -96Q-62 -144 -18 -148H18Q62 -144 122 -96Q66 -158 18 -165H-18Q-66 -158 -122 -96Z", "#6C7780")
            + line("M-94 -132Q-60 -172 -20 -183H18", "#EDF1F3", 5)
            + path("M-22 -196H22L19 -140H-19Z", "#8C979F") + path("M5 -196H22L19 -140H5Z", "#59636B") + line("M-15 -189L-13 -147", "#DDE3E7", 4))
    clear = line("M0 -100V132", field, 44)
    far, near = "M-340 236C-230 74 -90 62 34 150C120 92 220 96 340 210V300H-340Z", "M-340 262C-240 196 -150 190 -60 232C60 138 200 138 340 262V300H-340Z"
    rnd = random.Random(7)

    def crest(x):
        """The near ridge's height, by its two curves."""
        a, b = (((-340, 262), (-240, 196), (-150, 190), (-60, 232)), ((-60, 232), (60, 138), (200, 138), (340, 262)))[x > -60], None
        b = min((k / 60 for k in range(61)), key=lambda t: abs(sum(c * p[0] for c, p in zip(
            ((1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3), a)) - x))
        return sum(c * p[1] for c, p in zip(((1 - b) ** 3, 3 * b * (1 - b) ** 2, 3 * b * b * (1 - b), b ** 3), a))

    wood = ""
    for x in range(-280, 290, 15):
        y, tall = crest(x), rnd.uniform(22, 34)
        wood += path(f"M{x} {y - tall:.0f}L{x + 11} {y + 9:.0f}H{x - 11}Z", "#41655A")
    lit = "".join(path(f"M{x} {crest(x) + d - 20:.0f}L{x + 10} {crest(x) + d + 6:.0f}H{x - 10}Z", "#5E8A72" if (x // 23) % 2 else "#35544B")
                  for d in (30, 56) for x in range(-276 + d, 290, 23))
    ridges = (path(far, "#7F97AE", f' stroke="{field}" stroke-width="13"')
              + f'<clipPath id="ridge"><path d="{far}"/></clipPath><g clip-path="url(#ridge)">'
              + path("M-196 117C-150 96 -90 98 -60 112C-96 128 -116 160 -150 200H-240C-226 160 -214 138 -196 117ZM146 109C120 112 84 124 60 138C96 140 110 170 100 210H170C176 170 170 130 146 109Z", "#9DB1C4") + "</g>"
              + line(near, field, 13) + path(near, "#41655A") + wood + lit)
    return f'<g transform="translate(0 -48)">{turned(-50, pick, 0, 20)}{turned(50, clear + pick, 0, 20)}</g>' + ridges


def wheat_sheaf(field):
    """Three ears of bearded wheat with their leaves, bound in red ribbon as the crops in the Soviet republics' emblems were."""
    light, dark, deep, glow = "#F8CB55", "#D2932F", "#8E5B1E", "#FFE9AE"
    grain = (path("M0 0C-30 -14 -34 -46 -8 -70C18 -48 18 -18 0 0Z", light, f' stroke="{field}" stroke-width="6"')
             + path("M0 0C-6 -24 -8 -46 -8 -70C18 -48 18 -18 0 0Z", dark) + line("M-2 -8Q-8 -36 -8 -62", deep, 3.5)
             + line("M-17 -24Q-21 -40 -13 -54", glow, 4))
    beard = "".join(line(f"M{x} {y}L{x * 3.1 + 2:.0f} {y - 76}", dark, 3.5) for x in (-17, 17) for y in (-196, -158, -118))
    ear = beard + line("M0 -200V-262M-6 -200L-14 -256M8 -200L18 -254", dark, 3.5) + line("M0 210V-120", deep, 11) + line("M-2 210V-120", light, 5)
    for i in range(5):
        y = 6 - 40 * i
        ear += f'<g transform="translate(-5 {y}) rotate(-34)">{grain}</g><g transform="translate(5 {y}) scale(-1 1) rotate(-34)">{grain}</g>'
    ear += f'<g transform="translate(8 -166)">{grain}</g>'
    side = f'<g transform="translate(0 150) scale(0.9) translate(0 -150)">{ear}</g>'
    leaf = (path("M8 128C60 110 92 76 158 92C190 100 200 122 204 142C178 120 150 116 122 124C84 136 50 146 8 146Z", "#8D9A45")
            + path("M8 138C60 126 96 96 150 102C180 106 194 124 204 142C178 120 150 116 122 124C84 136 50 146 8 146Z", "#667331"))
    ribbon = (path("M-14 148C-34 176 -52 196 -84 214L-58 218L-52 240C-24 218 -6 190 6 158Z", "#6E0000")
              + path("M14 148C34 176 52 196 84 214L58 218L52 240C24 218 6 190 -6 158Z", RED)
              + path("M-46 122Q0 138 46 122L42 166Q0 180 -42 166Z", RED, f' stroke="{field}" stroke-width="7"')
              + line("M-38 136Q0 149 38 136M-36 153Q0 165 36 153", "#5E0000", 4))
    return (f'<g transform="translate(0 14) scale(.94)">{mirrored(leaf)}{turned(-34, side, 0, 150)}{turned(34, side, 0, 150)}{ear}{ribbon}</g>')


# The files keep the names the republics had at first; the second column has the names chosen since.
REPUBLICS = (
    ("new-england", "New England", "a pine tree", "#14241C"),
    ("new-dixie", "Magnolia", "a magnolia", "#25182A"),
    ("appalachia", "Appalachia", "crossed pickaxes over mountain ridges", "#15181C"),
    ("vermilion", "Vermilion", "a copper butte before the sun", "#2C1B14"),
    ("cascadia", "Cascadia", "a snow-capped volcano, firs and the sea", "#122830"),
    ("great-plains", "Heartland", "three ears of wheat", "#292213"),
    ("great-lakes", "Foundry", "a ladle pouring into five moulds", "#14242F"),
    ("greater-florida", "Florida", "a blazing sun", "#0A373B"),
    ("greater-texas", "Texas", "a lone star and the letters of Texas", "#121D38"),
    ("pacifica", "Pacifica", "a bear's paw on the sun", "#1B1C36"),
    ("alaska", "Alaska", "the Big Dipper and the North Star over mountains", "#0B1730"),
    ("hawaii", "Hawai\u02BBi", "a kalo plant", "#0A2C45"),
    ("puerto-rico", "Borik\u00E9n", "a coqui", "#20290F"),
    ("mid-atlantic", "Keystone", "Pennsylvania's keystone", "#2B3038"),
)


def emblem(field, device):
    """The gear with its teeth edged in gold, a device inside it, and the national star in its ring on the gear's top."""
    x, y = flag.CX, flag.CY
    edge = flag.edged(322, 366, 274)
    return (f'<g clip-path="url(#inside)"><g transform="translate({x:g} {y:g}) scale(0.95) translate(0 6)">{device(field)}</g></g>\n  {edge}\n  '
            f'<g transform="translate({x:g} {y - 322:g})">{dot(0, 0, 66, field)}{dot(0, 0, 56, GOLD)}{dot(0, 0, 47, RED)}'
            f'{facet_star(0, 0, 48, GLOW, AMBER)}</g>')
