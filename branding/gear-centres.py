# SPDX-License-Identifier: GPL-3.0-or-later
"""The centres of the gears, for the flags and the seals, drawn as Soviet orders and state emblems were: metal in light
and shadow, polished rays as behind the star of the Order of the Patriotic War, and, as in the Soviet republics'
emblems, each republic's own country behind its symbol. Adopted by vote, 1 Jan 2027 (README.md).

Owner's decision, 31 Dec 2026: the flags have these centres as well as the seals.
"""
import importlib
import math
import zlib

flag = importlib.import_module("flag-concept")
art = importlib.import_module("republic-flags")
tools = importlib.import_module("party-tools")
path, line, dot, oval, turned, shade = art.path, art.line, art.dot, art.oval, art.turned, art.shade
poly, pole, facet_star = art.poly, art.pole, art.facet_star
RED, GOLD, WHITE = flag.RED, flag.GOLD, flag.WHITE
GLOW, AMBER, BRONZE = art.GLOW, art.AMBER, "#7E5219"
DEEP = "#6E0000"                    # the red in shadow


def rays(f, y=60, n=36, k=.085, edge=.2):
    """Quiet engraved rays in the field's own colour, from a point low in the circle."""
    out = ""
    for i in range(n):
        a, b = 360 * i / n, 360 * (i + .5) / n
        out += poly([(0, y), pole(640, a, 0, y), pole(640, b, 0, y)], shade(f, k))
        out += line("M{:.1f} {:.1f}L{:.1f} {:.1f}".format(*pole(60, a, 0, y), *pole(640, a, 0, y)), shade(f, edge), 2)
    return out


def relief(d, light=GLOW, mid=GOLD, dark=AMBER, s=7):
    """Any shape as struck metal, lit from the upper left."""
    n = f"r{zlib.crc32(d.encode()):x}"
    return (f'<clipPath id="{n}"><path d="{d}"/></clipPath><clipPath id="{n}b"><path transform="translate({s} {s * 1.1:.1f})" d="{d}"/></clipPath>'
            f'{path(d, light)}<g clip-path="url(#{n})"><path transform="translate({s} {s * 1.1:.1f})" d="{d}" fill="{dark}"/>'
            f'<g clip-path="url(#{n}b)"><path transform="translate({-s} {-s * 1.1:.1f})" d="{d}" fill="{mid}"/></g></g>')


def ray_star(points, reach, waist, n, tones, turn=0):
    """A star of polished rays, <n> to each side of every point, each with a lit and a shaded half."""
    half, out = math.pi / points, ""
    ax, ay, bx, by = reach, 0, reach * waist * math.cos(half), reach * waist * math.sin(half)

    def edge(t):
        """How far the star's straight side is at an angle from its point."""
        return (ax * by - ay * bx) / (math.cos(t) * (by - ay) + math.sin(t) * (ax - bx))

    for i in range(points):
        for s in (-1, 1):
            for k in range(2 * n):
                u, v = (half * s * (k + e) / (2 * n) for e in (0, 1))
                out += poly([(0, 0)] + [pole(edge(abs(t)), math.degrees(t + 2 * half * i) + turn) for t in (u, v)], tones[k % 2])
    return out


def beads(r, n, size, fill):
    return "".join(dot(round(x, 1), round(y, 1), size, fill) for x, y in (pole(r, 360 * i / n) for i in range(n)))


def peak(x, y, w, base, light, dark, snow=()):
    h = base - y
    zig = [(x, y), (x - .05 * w, y + .2 * h), (x + .08 * w, y + .42 * h), (x - .03 * w, y + .68 * h), (x + .1 * w, base)]
    out = poly(zig + [(x - w, base)], light) + poly(zig + [(x + w, base)], dark)
    if snow:
        out += poly([(x, y), (x - .33 * w, y + .33 * h), (x - .24 * w, y + .3 * h), (x - .17 * w, y + .46 * h), (x - .07 * w, y + .32 * h), (x + .04 * w, y + .36 * h), (x - .05 * w, y + .2 * h)], snow[0])
        out += poly([(x, y), (x - .05 * w, y + .2 * h), (x + .04 * w, y + .36 * h), (x + .1 * w, y + .3 * h), (x + .17 * w, y + .48 * h), (x + .25 * w, y + .31 * h), (x + .34 * w, y + .34 * h)], snow[1])
    return out


def fir(x, y, k, light, dark):
    half = "M0 -78L26 -34H15L36 6H20L44 48H0Z"
    return f'<g transform="translate({x} {y}) scale({k})"><g transform="scale(-1 1)">{path(half, light)}</g>{path(half, dark)}</g>'


def water(y, colours, gap=26, w=8, rise=16):
    return "".join(art.wave(y + gap * i, c, w, rise, 45) for i, c in enumerate(colours))


def block(y, fill):
    return path(f"M-300 {y}H300V300H-300Z", fill)


# --- the union, the party and the services, in the flag's own coordinates

def centred(body):
    return f'<g transform="translate({flag.CX:g} {flag.CY:g})">{body}</g>'


def hub(r, field):
    """The star in its ring, in relief."""
    return (dot(0, 0, r + 25, field) + dot(0, 0, r + 13, AMBER) + dot(-1.5, -1.5, r + 11, GOLD) + dot(0, 0, r, RED)
            + "".join(poly([(0, 0), pole(r, a), pole(r, a + 9)], DEEP) for a in range(0, 360, 18)) + facet_star(0, 0, r + 1.5, GLOW, AMBER)
            + line("".join("M{:.1f} {:.1f}L0 0".format(*pole((r + 1.5) * .4, 72 * i + 36)) for i in range(5)), GOLD, 1))


def stars():
    """The red star on a star of gold rays, and the gold star in its ring."""
    burst = ray_star(5, 256, .62, 9, (AMBER, BRONZE), 36)
    big = flag.star(252)
    ridge = line("".join("M{:.1f} {:.1f}L{:.1f} {:.1f}".format(*pole(140, 72 * i), *pole(232, 72 * i)) for i in range(5)), AMBER, 3.5)
    return "\n  ".join([flag.edged(322, 366, 274), centred(burst),
                        f'<path d="{big}" fill="{RED}" stroke="{flag.BLACK}" stroke-width="24" stroke-linejoin="round"/>',
                        f'<path d="{big}" fill="{RED}" stroke="{GOLD}" stroke-width="7" stroke-linejoin="round"/>',
                        centred(ridge + hub(116, flag.BLACK) + beads(122.5, 60, 2.6, BRONZE))])


def party():
    """The hammer and the sickle crossed behind an upright sword, on a red disc."""
    front = tools.sword(34, 832, 972, 29, 88, 21)
    defs = tools.mask("sickle", tools.cut(front, 17), tools.cut(tools.CROSSED_HAMMER, 17)) + tools.mask("hammer", tools.cut(front, 17))
    fuller = poly([(500, 90), (509, 180), (507, 800), (493, 800), (491, 180)], BRONZE) + line("M500 850V938", BRONZE, 7) + line("M484 862H516M484 886H516M484 910H516", BRONZE, 7)
    body = (f'<g mask="url(#sickle)">{relief(tools.CROSSED_SICKLE, s=9)}</g><g mask="url(#hammer)">{relief(tools.CROSSED_HAMMER, s=9)}</g>'
            + relief(front, s=6) + fuller)
    ground = "".join(poly([(0, 0), pole(244, a), pole(244, a + 5)], DEEP) for a in range(0, 360, 10))
    return defs, "\n  ".join([flag.edged(322, 366, 282), centred(dot(0, 0, 268, AMBER) + dot(-2, -2, 264, GOLD) + beads(260, 84, 3, BRONZE) + dot(0, 0, 252, RED) + ground
                              + f'<circle r="238" fill="none" stroke="{DEEP}" stroke-width="5"/>'),
                              f'<g transform="translate({flag.CX:g} {flag.CY:g}) scale(0.45) translate(-500 -503)">{body}</g>'])


def service(field, device):
    """The gear, and the star in its ring on a device."""
    return "\n  ".join([flag.edged(322, 366, 274), device, centred(hub(84, field))])


def swords():
    olive = (shade(flag.OLIVE, .30), shade(flag.OLIVE, .16))
    burst = ray_star(4, 262, .66, 10, olive)
    blade = tools.sword(6, 806, 994, 37, 112, 23)
    one = relief(blade, s=8) + poly([(500, 90), (510, 200), (508, 770), (492, 770), (490, 200)], BRONZE) + line("M480 846H520M480 874H520M480 902H520M480 930H520", BRONZE, 8)
    gap = f'<path d="{blade}" fill="{flag.OLIVE}" stroke="{flag.OLIVE}" stroke-width="30" stroke-linejoin="round"/>'
    return centred(burst + f'<defs><g id="sword">{gap}{one}</g></defs>' + "".join(f'<use href="#sword" transform="rotate({a}) scale(.53) translate(-500 -500)"/>' for a in (-45, 45)))


def anchor():
    n = flag.NAVY
    arms = ("M-176 62C-168 162 -84 232 0 240C84 232 168 162 176 62L138 88C124 148 66 190 0 196C-66 190 -124 148 -138 88Z")
    sea = poly([(-300, 70), (300, 70), (300, 300), (-300, 300)], shade(n, .05)) + water(78, [shade(n, k) for k in (.42, .34, .27, .22, .18, .14, .1)], 27, 8)
    ring = f'<circle cy="-204" r="27" fill="none" stroke="{AMBER}" stroke-width="17"/><circle cx="-1.5" cy="-205.500" r="27" fill="none" stroke="{GOLD}" stroke-width="11"/>'
    gap = f'<g stroke="{n}" stroke-width="18" stroke-linejoin="round">' + "".join(path(d, n) for d in (arms, "M-188 18L-208 116L-100 92Z", "M188 18L208 116L100 92Z", "M-17 -182H17V210H-17Z", "M-104 -160H104V-132H-104Z")) + "</g>"
    body = ring + relief("M-17 -182H17V210H-17Z", s=5) + relief("M-104 -160H104V-132H-104Z", s=4) + relief(arms, s=6) + relief("M-188 18L-208 116L-100 92Z", s=6) + relief("M188 18L208 116L100 92Z", s=6)
    way = "M0 -204C60 -190 76 -150 40 -118C4 -92 -50 -90 -44 -60M44 60C60 92 -40 100 -44 130C-46 160 40 156 46 186C50 214 96 224 128 206"
    rope = line(way, n, 24) + line(way, "#B9A27A", 14) + f'<path d="{way}" fill="none" stroke="#6E5B3C" stroke-width="14" stroke-dasharray="3 9"/>'
    return f'<clipPath id="well"><circle r="271"/></clipPath>' + centred(f'<g clip-path="url(#well)">{rays(n, 70, 32, .07, .16)}{sea}</g>{gap}{body}{rope}')


# --- the republics; each is given its field's colour

def new_england(f):
    far, mid = shade(f, .16, "#7FB0A0"), shade(f, .28, "#7FB0A0")
    hills = path("M-300 110Q-220 40 -130 84T40 70T190 50T300 90V300H-300Z", far) + "".join(fir(x, y, k, mid, far) for x, y, k in (
        (-262, 120, .8), (-214, 104, .95), (-160, 122, .75), (160, 112, .8), (212, 98, 1), (262, 116, .8)))
    sea = block(150, "#1D3F4A") + water(164, ("#5E94A0", "#41737F", "#2F5B67", "#264D58"), 28, 6, 14)
    rock = poly([(-190, 262), (-168, 222), (-118, 196), (-62, 204), (-20, 188), (44, 198), (96, 190), (150, 214), (188, 262), (188, 300), (-190, 300)], "#6C747A")
    rock += poly([(-168, 222), (-118, 196), (-62, 204), (-84, 232), (-140, 240)], "#A3ACB1") + poly([(-20, 188), (44, 198), (20, 226), (-44, 224)], "#949DA3") + poly([(96, 190), (150, 214), (188, 262), (120, 250)], "#4A5157") + poly([(-44, 224), (20, 226), (120, 250), (60, 300), (-60, 300)], "#555D63")
    return rays(f, 110) + hills + sea + rock + f'<g transform="translate(0 -22) scale(.96)">{art.white_pine(f)}</g>'


def keystone(f):
    """Pennsylvania's keystone, holding up the arch of a bridge over the city's river."""
    pts = [(-144, -184), (144, -184), (109, -106), (192, -106), (96, 184), (-96, 184), (-192, -106), (-109, -106)]
    face = [(-113, -164), (113, -164), (78, -86), (164, -86), (82, 164), (-82, 164), (-164, -86), (-78, -86)]
    tones = (GLOW, AMBER, "#FFF1C8", AMBER, BRONZE, GOLD, GLOW, "#FFDF8C")
    key = "".join(poly([pts[i], pts[(i + 1) % 8], face[(i + 1) % 8], face[i]], tones[i]) for i in range(8)) + poly(face, GOLD)
    key += line("M" + "L".join(f"{x * .86:.0f} {y * .86:.0f}" for x, y in face) + "Z", AMBER, 4)
    cy, inner, outer, stones = 96, 168, 262, ""
    for i in range(-4, 5):
        a, b = i * 20 - 10, i * 20 + 10
        q = [pole(inner, a, 0, cy), pole(outer, a, 0, cy), pole(outer, b, 0, cy), pole(inner, b, 0, cy)]
        stones += poly(q, "#949BA3" if i % 2 else "#838A93", f' stroke="{f}" stroke-width="6"')
        stones += line("M{:.1f} {:.1f}L{:.1f} {:.1f}".format(*pole(outer - 9, a + 2.5, 0, cy), *pole(outer - 9, b - 2.5, 0, cy)), "#C6CCD2", 6)
        stones += line("M{:.1f} {:.1f}L{:.1f} {:.1f}".format(*pole(inner + 9, a + 3.5, 0, cy), *pole(inner + 9, b - 3.5, 0, cy)), "#5C636C", 6)
    city = "".join(poly([(x, 190), (x, 190 - t), (x + w, 190 - t), (x + w, 190)], shade(f, k)) + "".join(
        dot(x + w * u, 190 - t + 14 + 16 * v, 2.6, "#E0AC47") for u in (.3, .7) for v in range(max(0, int((t - 22) / 16))))
        for x, w, t, k in ((-150, 34, 62, .18), (-112, 30, 104, .25), (-78, 40, 76, .16), (-34, 32, 92, .24), (2, 36, 70, .17), (42, 30, 120, .26), (76, 38, 84, .18), (118, 32, 58, .24)))
    piers = poly([(-262, 99), (-168, 99), (-168, 300), (-262, 300)], "#838A93") + poly([(168, 99), (262, 99), (262, 300), (168, 300)], "#747B84") + line("M-262 168H-168M-262 220H-168M168 168H262M168 220H262M-214 99V168M-234 168V220M214 99V168M234 168V220", f, 5)
    river = block(188, "#2C4656") + water(198, ("#8FB0BF", "#648A9B", "#476B7C", "#395868"), 22, 6, 12)
    return rays(f, 120, 36, .07, .16) + city + river + piers + stones + f'<g transform="translate(0 -92) scale(.7)">{poly(pts, f, f""" stroke="{f}" stroke-width="26" stroke-linejoin="round" """)}{key}</g>'


def magnolia(f):
    edge = f' stroke="{f}" stroke-width="7" stroke-linejoin="round"'
    leaf = (path("M0 -60C-62 -110 -58 -200 0 -254C58 -200 62 -110 0 -60Z", "#6E9A62", edge) + path("M0 -60V-254C58 -200 62 -110 0 -60Z", "#466F45")
            + line("M0 -70V-240", "#BBD6A4", 4) + line("M0 -150L-30 -184M0 -180L-25 -211M0 -210L-15 -230M0 -150L30 -184M0 -180L25 -211M0 -210L15 -230", "#9DBF8C", 2.5))
    petal = (path("M0 0C-92 -52 -88 -158 0 -200C88 -158 92 -52 0 0Z", "#FFFDF6", edge) + path("M0 0C26 -60 24 -140 0 -200C88 -158 92 -52 0 0Z", "#DDD5E0")
             + line("M-8 -60Q-34 -110 -14 -176M-22 -62Q-56 -106 -38 -152M10 -60Q34 -110 16 -174M24 -62Q56 -106 40 -150", "#B9AEC2", 2.5))
    inner = (path("M0 10C-62 -24 -60 -96 0 -128C60 -96 62 -24 0 10Z", "#FFFFFF", edge) + path("M0 10C18 -30 18 -90 0 -128C60 -96 62 -24 0 10Z", "#E6DFE6")
             + line("M-8 -46Q-26 -76 -10 -108M12 -46Q28 -76 14 -106", "#C3B8C8", 2.5))
    heart = (dot(0, 0, 40, f) + "".join(turned(a, path("M-4 -18L0 -37L4 -18Z", "#C4566A")) for a in range(0, 360, 20)) + dot(0, 0, 24, AMBER)
             + "".join(dot(round(9 * k ** .5 * math.cos(2.4 * k) * .62, 1), round(9 * k ** .5 * math.sin(2.4 * k) * .62, 1), 3.4, GLOW if k % 2 else GOLD) for k in range(1, 15)))
    bayou = block(150, shade(f, .08, "#D3B8E0")) + water(160, [shade(f, k, "#D3B8E0") for k in (.42, .34, .27, .2, .15)], 26, 6)
    return rays(f, 0, 36) + bayou + "".join(turned(a, leaf) for a in (30, 90, 150, 210, 270, 330)) + "".join(turned(a, petal) for a in range(0, 360, 60)) + "".join(turned(a, inner) for a in (30, 150, 270)) + heart


def appalachia(f):
    low = shade(f, .14, "#9DB1C4")
    far = "".join(path(f"M-300 {y}Q-200 {y - 70} -110 {y - 20}T70 {y - 34}T300 {y - 10}V300H-300Z", shade(f, k, "#9DB1C4")) for y, k in ((60, .1), (104, .17)))
    tipple = lambda x, s: f'<g transform="translate({x} 92) scale({s} 1)">' + line("M-26 60L-8 -62H8L26 60M-20 20H20M-15 -18H15M-20 20L15 -18M20 20L-15 -18M8 -62L58 60", shade(f, .38, "#9DB1C4"), 6) + f'<circle cy="-70" r="15" fill="none" stroke="{shade(f, .5, "#9DB1C4")}" stroke-width="6"/></g>'
    return rays(f, 90) + far + tipple(-196, -1) + tipple(196, 1) + art.miners_picks(f)


def vermilion(f):
    r, y = 236, 76
    x = math.sqrt(r * r - y * y)
    sky = dot(0, 0, r, "#DDA843") + '<clipPath id="disc2"><circle r="236"/></clipPath><g clip-path="url(#disc2)">' + "".join(
        poly([(0, y), pole(500, a, 0, y), pole(500, a + 5, 0, y)], "#C78A2E") for a in range(-95, 95, 10)) + dot(0, y - 60, 96, "#F4CF73")
    rock = f"M-184 {y}L-128 14L-98 0L-86 -112H86L98 0L128 14L184 {y}Z"
    lit = (path(rock, "#B85F2C") + poly([(40, -112), (86, -112), (98, 0), (128, 14), (184, y), (70, y), (50, 0)], "#7E3A1C")
           + poly([(-86, -112), (86, -112), (88, -92), (-88, -92)], "#D67B42") + poly([(40, -112), (86, -112), (88, -92), (42, -92)], "#9A4C24")
           + line("M-98 0H98", "#8C441F", 6) + line("M-56 -84L-60 -12M-16 -84V-12M20 -84L22 -12", "#8C441F", 6) + line("M64 -84L72 -12", "#5E2710", 6)
           + line("M-108 14L-146 68M-62 12L-82 68M-8 12L-12 68", "#D67B42", 6))
    small = lambda s: f'<g transform="scale({s} 1)">' + poly([(-236, y), (-214, 30), (-206, -20), (-172, -20), (-164, 34), (-140, y)], "#9A4C24") + poly([(-182, -20), (-172, -20), (-164, 34), (-140, y), (-180, y)], "#6E3015") + "</g>"
    river = path(f"M-{x:.0f} {y}H{x:.0f}V300H-{x:.0f}Z", "#2A4F86") + "".join(line(f"M{-w + o} {yy}H{w + o}", c, 6) for yy, w, o, c in (
        (96, 150, 0, "#8A6A6A"), (116, 110, 20, "#6E8FC0"), (136, 120, -26, "#4B72AC"), (156, 70, 30, "#6E8FC0"), (178, 90, -10, "#3F659E"), (200, 44, 16, "#6E8FC0")))
    return rays(f, 60, 36, .1, .2) + dot(0, 0, r + 9, f) + sky + small(1) + small(-1) + line(rock, "#DDA843", 10) + lit + river + line(f"M-{x:.0f} {y}H{x:.0f}", f, 9) + "</g>"


def cascadia(f):
    rock = "M-290 138L-62 -168L-28 -186L0 -176L32 -188L62 -168L290 138Z"
    hill = (path(rock, "#6F9DB0") + poly([(0, -176), (32, -188), (62, -168), (290, 138), (30, 138), (14, 40), (36, -30), (8, -90)], "#416E83")
            + line("M-60 -60L-128 70M-20 -30L-50 90M-100 -20L-190 100", "#9CC3D2", 6) + line("M84 -50L150 80M50 0L86 100M130 20L196 110", "#2F5567", 6))
    snow = (path("M-62 -168L-28 -186L0 -176L32 -188L62 -168L128 -80L92 -98L66 -50L34 -92L2 -34L-32 -88L-62 -52L-90 -100L-128 -80Z", WHITE)
            + path("M0 -176L32 -188L62 -168L128 -80L92 -98L66 -50L34 -92L2 -34L10 -90Z", "#B9CFDB") + line("M-40 -160L-66 -96M-16 -164L-22 -106M36 -170L44 -112M58 -158L80 -112", "#8FB0C0", 3.5))
    firs = "".join(fir(x, y, k, "#4C8068", "#274F45") for x, y, k in ((-240, 92, 1.1), (-188, 104, 1.2), (-132, 108, .95), (-84, 114, .75), (84, 114, .75), (132, 108, .95), (188, 104, 1.2), (240, 92, 1.1)))
    mid = poly([(-300, 140), (-150, 122), (-40, 130), (60, 124), (160, 120), (300, 140), (300, 170), (-300, 170)], "#1E3F38")
    side = peak(-250, 20, 110, 150, "#3E6A7C", "#2B5061") + peak(250, 20, 110, 150, "#3E6A7C", "#2B5061")
    return rays(f, 60) + side + hill + snow + firs + mid + block(154, "#17404E") + water(164, (WHITE, "#8FC0CE", "#5E98AA", "#3F7587", "#2E5D6E"), 26, 8)


def heartland(f):
    gold = "#8A6A2A"
    rows = "".join(poly([(x * .08, 74), ((x + 46) * .08, 74), (x + 46, 300), (x, 300)], "#8E6E2C" if i % 2 else "#5E4A20") for i, x in enumerate(range(-1150, 1150, 46)))
    lift = lambda s: f'<g transform="translate({s * 206} 0) scale({s} 1)">' + "".join(poly([(x, 76), (x, t), (x + 24, t), (x + 24, 76)], c) + oval(x + 12, t, 12, 6, c) for x, t, c in ((-44, -4, "#6F6248"), (-18, -4, "#5E533E"), (8, -4, "#4E4534"))) + poly([(-30, -4), (-30, -50), (-8, -64), (14, -50), (14, -4)], "#7C6E52") + "</g>"
    return rays(f, 74, 36, .11, .24) + lift(1) + lift(-1) + block(74, "#4A3A1A") + rows + line("M-300 74H300", gold, 5) + art.wheat_sheaf(f)


def foundry(f):
    beam = "#33444F"
    truss = (line("M-300 -150H300M-300 -196H300" + "".join(f"M{x} -196L{x + 32} -150L{x + 64} -196" for x in range(-320, 320, 64)), beam, 8)
             + line("M-214 -150V300M214 -150V300M-244 -150V300M244 -150V300" + "".join(f"M{s * 214} {y}L{s * 244} {y + 30}L{s * 214} {y + 60}" for s in (-1, 1) for y in range(-150, 240, 60)), beam, 7))
    glow = "".join(poly([(0, 120), pole(420, a, 0, 120), pole(420, a + 6, 0, 120)], "#3E2A24") for a in range(-96, 96, 12)) + "".join(
        poly([(0, 120), pole(150, a, 0, 120), pole(150, a + 6, 0, 120)], "#6E3A20") for a in range(-96, 96, 12))
    floor = block(206, "#27343D") + line("M-300 210H300", "#6B7780", 7) + line("M-240 300L-90 212M-120 300L-45 212M0 300V212M120 300L45 212M240 300L90 212", "#3C4D58", 5)
    return glow + truss + floor + art.ladle(f)


def florida(f):
    half = "M-29 -96C-46 -138 2 -158 -15 -196C-22 -216 -8 -238 12 -256"
    flame = (path(half + "C10 -230 31 -212 24 -184C15 -156 40 -140 29 -96Z", GOLD, f' stroke="{f}" stroke-width="5"')
             + path("M12 -256C10 -230 31 -212 24 -184C15 -156 40 -140 29 -96H2C16 -136 6 -152 8 -186C9 -214 2 -230 12 -256Z", "#D9882B"))
    ray = path("M-11 -112L0 -210L0 -112Z", WHITE) + path("M0 -112V-210L11 -112Z", "#C9D8D2")
    disc = dot(0, 0, 112, f) + dot(0, 0, 101, AMBER) + dot(-2, -2, 97, GOLD) + "".join(poly([(0, 0), pole(88, a), pole(88, a + 7.5)], "#FFDA78") for a in range(0, 360, 15)) + dot(0, 0, 52, GOLD) + dot(-4, -4, 44, GLOW) + beads(93, 48, 2.4, BRONZE)
    sun = "".join(turned(a, ray) for a in range(15, 360, 30)) + "".join(turned(a, flame) for a in range(0, 360, 30)) + disc
    glint = "".join(line(f"M{-w} {y}H{w}", "#F2C14B", 6) for y, w in ((182, 70), (208, 50), (234, 30), (258, 16)))
    sea = block(160, "#0F5258") + water(162, ("#BFE3DA", "#6DB8B2", "#3F918F", "#2B7476", "#1F6064"), 26, 8) + glint
    return rays(f, -20, 36) + f'<g transform="translate(0 -24) scale(.92)">{sun}</g>' + sea


def texas(f):
    letters = "".join(art.words(ch, 190 * math.sin(math.radians(a)), round(43 - 190 * math.cos(math.radians(a)), 1), 120, WHITE) for ch, a in zip("TEXAS", (-36, 36, 108, 180, 252)))
    land = path("M-300 176Q-180 140 -60 168T160 160T300 176V300H-300Z", shade(f, .13, "#A9BBE6")) + path("M-300 214Q-160 184 0 208T300 204V300H-300Z", shade(f, .2, "#A9BBE6"))
    return rays(f, 0, 40, .1, .22) + land + facet_star(0, 0, 205, WHITE, "#AEB9CC") + line("".join("M{:.1f} {:.1f}L{:.1f} {:.1f}".format(*pole(30, 72 * i), *pole(190, 72 * i)) for i in range(5)), "#7F8CA6", 2.5) + letters


def pacifica(f):
    paw = art.bear_paw(f)
    spokes = "".join(poly([(0, 0), pole(194, a), pole(194, a + 3.75)], "#E9AE38") for a in [7.5 * i for i in range(48)])
    cut = paw.index(dot(0, 0, 176, "#F9D06A"))
    return rays(f, 0, 36) + paw[:cut] + spokes + beads(187, 72, 3, BRONZE) + paw[cut:]


def alaska(f):
    def ribbon(y, tall, p, fill):
        xs = range(-300, 301, 20)
        b = lambda x, k: 24 * math.sin(x / 90 + p) + 9 * math.sin(x / 31 + p * k)
        return poly([(x, y + b(x, 1)) for x in xs] + [(x, y + tall + b(x, 2)) for x in reversed(xs)], fill)
    sky = ribbon(-180, 90, 1, "#123D4C") + ribbon(-140, 36, 1, "#1E5C5E") + ribbon(-40, 80, 3, "#123D4C") + ribbon(-6, 30, 3, "#1E5C5E")
    snow = (WHITE, "#AFC3DA")
    land = (peak(-190, 96, 130, 232, "#55719A", "#30466E", snow) + peak(206, 90, 130, 232, "#55719A", "#30466E", snow) + peak(10, 70, 190, 236, "#6785AE", "#3A5480", snow))
    firs = "".join(fir(x, 214, k, "#2F5E5A", "#17393C") for x, k in ((-226, .8), (-188, .62), (-150, .74), (150, .74), (188, .62), (226, .8)))
    places = ((-214, -34), (-138, -78), (-64, -36), (14, 26), (16, 132), (134, 142), (138, 34))
    dip = "".join(facet_star(x, y, 48, WHITE, "#AEBED8") for x, y in places) + "".join(path(f"M-4 0L0 -112L4 0L0 112Z", GLOW, f' transform="translate(142 -126) rotate({a})"') for a in (0, 90)) + facet_star(142, -126, 84, GLOW, AMBER)
    return sky + land + firs + block(232, "#16345A") + water(240, ("#8FB2D6", "#4F77A6"), 24, 6, 12) + f'<g transform="translate(0 -72) scale(.8)">{dip}</g>'


def hawaii(f):
    def pali(x, y, w, l, d):
        out = poly([(x - w, 120), (x - w * .5, y + 50), (x - w * .2, y + 22), (x, y), (x + w * .25, y + 30), (x + w * .6, y + 60), (x + w, 120)], l)
        return out + line("".join(f"M{x + w * u:.0f} {y + 26 + 90 * abs(u):.0f}L{x + w * u * 1.25:.0f} 118" for u in (-.6, -.4, -.2, 0, .2, .4, .6)), d, 6)
    back = pali(-170, -70, 190, "#2F6E66", "#1F5250") + pali(180, -90, 190, "#2F6E66", "#1F5250")
    ponds = block(112, "#1B5A66") + "".join(path(f"M-300 {y}Q0 {y + 34} 300 {y}V{y + 10}Q0 {y + 46} -300 {y + 10}Z", "#4E7C4A") + line(f"M{-200 + o} {y + 30}H{-120 + o}M{110 - o} {y + 32}H{190 - o}", "#7FC0C6", 5) for y, o in ((118, 0), (160, 20), (204, 44)))
    return rays(f, 60) + back + ponds + art.kalo_plant(f)


def boriken(f):
    peaks = path("M-300 90Q-220 0 -130 40T30 10T180 20T300 70V300H-300Z", shade(f, .12, "#7FB070")) + path("M-300 150Q-200 80 -90 120T130 100T300 130V300H-300Z", shade(f, .2, "#7FB070"))
    blade = "M0 282C-112 200 -136 40 -112 -90C-94 -190 -50 -250 0 -292C50 -250 94 -190 112 -90C136 40 112 200 0 282Z"
    veins = "".join(line(f"M0 {y}Q{s * 60} {y - 22} {s * 124} {y - 64}", "#2E5A2C" if s > 0 else "#6FA255", 4) for s in (-1, 1) for y in range(-220, 270, 30))
    notch = "".join(path(f"M{s * 150} {y}L{s * 62} {y + 34}L{s * 150} {y + 16}Z", shade(f, .16, "#7FB070")) for s, y in ((-1, -60), (1, -110), (-1, 90), (1, 50)))
    leaf = f'<g transform="rotate(38)"><clipPath id="blade"><path d="{blade}"/></clipPath>{path(blade, "#4E8444")}<g clip-path="url(#blade)">{path("M0 -300H200V300H0Z", "#3B6B36")}{veins}{line("M0 -292V282", "#A9CC7C", 8)}{notch}</g></g>'
    return rays(f, 60) + peaks + leaf + art.tree_frog("#24421F")


CENTRES = {"new-england": new_england, "mid-atlantic": keystone, "new-dixie": magnolia, "appalachia": appalachia, "vermilion": vermilion, "cascadia": cascadia,
           "great-plains": heartland, "great-lakes": foundry, "greater-florida": florida, "greater-texas": texas, "pacifica": pacifica, "alaska": alaska,
           "hawaii": hawaii, "puerto-rico": boriken}
