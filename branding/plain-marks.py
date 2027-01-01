#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The plain versions of the seals: each in one colour, for stamps, embossing and photocopies, and a small
badge of each, for menus, lists and pins. Adopted by vote, 1 Jan 2027 (README.md).

Every symbol is drawn here again as a few flat shapes with clear gaps between them, because the gears' centres
(gear-centres.py) are too fine for either use. The one-colour seals have the frame of republic-seals.py round them.

    python3 branding/plain-marks.py

Writes these to branding/src and, with rsvg-convert (librsvg), a PNG of each, on a clear ground, to branding/:
    seal-ink-*.svg    a seal in one colour
    badge-*.svg       a gear and its symbol, in colour
    badge-ink-*.svg   the same in one colour

A one-colour drawing is a single black rectangle seen through a mask, so the paper shows through everything that isn't
ink, and changing that rectangle's fill changes the colour of the whole.
"""
import importlib
import math
import os
import re
import subprocess

flag = importlib.import_module("flag-concept")
art = importlib.import_module("republic-flags")
tools = importlib.import_module("party-tools")
seals = importlib.import_module("republic-seals")
path, line, dot, oval, poly, pole, turned, mirrored = art.path, art.line, art.dot, art.oval, art.poly, art.pole, art.turned, art.mirrored
GOLD, WHITE, RED = flag.GOLD, flag.WHITE, flag.RED
INK, PAPER = "#FFFFFF", "#000000"   # in a mask, white is what shows

# The symbols. Each is drawn round (0, 0) inside a circle of 255, from a main colour <a>, a second one <b> and the
# ground <c>. Where two shapes meet there is ground between them, so that it still reads when <a> and <b> are both ink.
# <small> leaves out what is lost on a badge.


def ringed(r, a, c):
    """The star in its ring."""
    return dot(0, 0, r + 30, c) + dot(0, 0, r + 17, a) + dot(0, 0, r, c) + art.star(0, 0, r - 5, a)


def national(a, b, c, small):
    d = poly([pole(252 if i % 2 == 0 else 252 * .46, 36 * i) for i in range(10)], b, f' stroke="{a}" stroke-width="16" stroke-linejoin="round"')
    return d + ringed(104, a, c)


def party(a, b, c, small):
    front = tools.sword(34, 832, 972, 32, 92, 23)

    def clear(d):
        return path(d, c, f' stroke="{c}" stroke-width="44" stroke-linejoin="round"')
    body = (path(tools.CROSSED_SICKLE, a) + clear(tools.CROSSED_HAMMER) + path(tools.CROSSED_HAMMER, a) + clear(front) + path(front, a))
    return f'<g transform="scale(.5) translate(-500 -503)">{body}</g>'


def army(a, b, c, small):
    blade = tools.sword(6, 800, 994, 42, 120, 28)
    one = path(blade, c, f' stroke="{c}" stroke-width="44" stroke-linejoin="round"') + path(blade, a)
    return "".join(f'<g transform="rotate({t}) scale(.52) translate(-500 -500)">{one}</g>' for t in (-45, 45)) + ringed(86, a, c)


def navy(a, b, c, small):
    arms = "M-176 62C-168 162 -84 232 0 244C84 232 168 162 176 62L134 88C120 144 66 184 0 190C-66 184 -120 144 -134 88Z"
    return (f'<circle cy="-204" r="31" fill="none" stroke="{a}" stroke-width="21"/>' + path("M-20 -182H20V210H-20ZM-112 -158H112V-122H-112Z", a) + path(arms, a)
            + path("M-188 10L-214 124L-92 96ZM188 10L214 124L92 96Z", a) + ringed(82, a, c))


def new_england(a, b, c, small):
    """A white pine: uneven boughs, swept up at their ends."""
    out = ""
    for s, y, reach, rise, fat in ((-1, 146, 184, 40, 66), (1, 112, 206, 48, 66), (-1, 60, 200, 48, 62), (1, 24, 158, 42, 60), (-1, -24, 142, 40, 54),
                                   (1, -62, 138, 42, 52), (-1, -92, 96, 32, 38), (1, -98, 74, 26, 30)):
        out += path(f"M0 {y}Q{s * reach * .55:g} {y + 10} {s * reach} {y - rise}Q{s * reach * .8:g} {y - rise - fat * .7:g} {s * reach * .45:g} {y - fat}T0 {y - fat - 8}Z", a)
    return (out + path("M-16 -160H16L32 180H-32Z", c) + path("M-54 -158Q-44 -222 0 -256Q44 -222 54 -158Q0 -184 -54 -158Z", a, f' stroke="{c}" stroke-width="12"')
            + path("M-5 -152H5L18 176Q22 204 56 220H-56Q-22 204 -18 176Z", b) + line("M-112 234H112", b, 18))


def keystone(a, b, c, small):
    pts = [(-144, -184), (144, -184), (109, -106), (192, -106), (96, 184), (-96, 184), (-192, -106), (-109, -106)]
    inner = "M-108 -160H108L72 -82H159L79 160H-79L-159 -82H-72Z"
    return f'<g transform="scale(1.16)">{poly(pts, a)}{f"""<path d="{inner}" fill="none" stroke="{c}" stroke-width="11"/>"""}</g>'


def magnolia(a, b, c, small):
    gap = f' stroke="{c}" stroke-width="14" stroke-linejoin="round"'
    leaf = path("M0 -60C-60 -110 -56 -204 0 -256C56 -204 60 -110 0 -60Z", b, gap) + line("M0 -150V-226", c, 9)
    petal = path("M0 0C-98 -52 -94 -162 0 -206C94 -162 98 -52 0 0Z", a, gap)
    inner = path("M0 10C-62 -24 -60 -98 0 -130C60 -98 62 -24 0 10Z", a, gap)
    return ("".join(turned(t, leaf) for t in range(30, 360, 60)) + "".join(turned(t, petal) for t in range(0, 360, 60))
            + "".join(turned(t, inner) for t in (30, 150, 270)) + dot(0, 0, 40, c) + dot(0, 0, 25, a))


def appalachia(a, b, c, small):
    handle, head = "M-13 -170H13L18 150H-18Z", "M-142 -92Q-84 -186 -24 -202H24Q84 -186 142 -92Q74 -142 24 -146H-24Q-74 -142 -142 -92Z"
    pick = path(handle, a) + path(head, a)
    clear = path(handle + head, c, f' stroke="{c}" stroke-width="30"')
    near = "M-238 92Q-150 48 -70 104Q40 190 120 120Q180 66 238 92A255 255 0 0 1 -238 92Z"
    return (f'<g transform="translate(0 -44)">{turned(-46, pick, 0, 20)}{turned(46, clear + pick, 0, 20)}</g>'
            + path(near, b, f' stroke="{c}" stroke-width="18"') + line("M-176 168Q-90 128 -8 178T176 168", c, 13))


def florida(a, b, c, small):
    flame = path("M-31 -106C-50 -146 4 -160 -14 -200C-20 -220 -6 -240 14 -255C12 -230 35 -212 28 -184C18 -156 44 -144 31 -106Z", a)
    return "".join(turned(t, flame) for t in range(0, 360, 36 if small else 30)) + dot(0, 0, 118, c) + dot(0, 0, 104, a) + dot(0, 0, 74, c) + dot(0, 0, 60, a)


def foundry(a, b, c, small):
    """A ladle and five moulds, one for each of the republic's states."""
    pot = path("M-120 -104H104V-66H-120Z", b) + path("M-98 -52H92L70 78Q0 104 -70 78Z", b) + dot(0, 8, 30, c) + dot(0, 8, 15, b)
    moulds = "".join(path(f"M{x - 27} 134H{x + 27}L{x + 31} 206H{x - 31}Z", b) for x in range(-148, 149, 74))
    return (f'<g transform="translate(100 -116) rotate(-40) scale(.92)">{pot}</g>'
            + path("M-4 -136Q-52 -128 -52 -66V108H4V-62Q4 -92 22 -106Z", a, f' stroke="{c}" stroke-width="12"') + moulds)


def heartland(a, b, c, small):
    grain = path("M0 0C-40 -12 -46 -52 -12 -84C22 -58 20 -20 0 0Z", a, f' stroke="{c}" stroke-width="9"')
    ear = line("M0 150V-120", a, 15) + "".join(f'<g transform="translate(0 {y})">{mirrored(turned(-24, grain))}</g>' for y in (20, -34, -88, -142)) + f'<g transform="translate(10 -170)">{grain}</g>'
    side = f'<g transform="translate(0 150) scale(.92) translate(0 -150)">{ear}</g>'
    feet = line("M0 150V236M-16 150L-58 228M16 150L58 228", a, 15)
    return (f'<g transform="translate(0 10)">{feet}{turned(-38, side, 0, 150)}{turned(38, side, 0, 150)}{ear}'
            + path("M-50 124Q0 140 50 124L44 172Q0 188 -44 172Z", b, f' stroke="{c}" stroke-width="14"') + "</g>")


def texas(a, b, c, small):
    if small:
        return art.star(0, 16, 250, a)
    return art.star(0, 0, 200, a) + "".join(art.words(ch, 192 * math.sin(math.radians(t)), round(46 - 192 * math.cos(math.radians(t)), 1), 128, a) for ch, t in zip("TEXAS", (-36, 36, 108, 180, 252)))


def vermilion(a, b, c, small):
    sun = path("M-238 84A252 252 0 1 1 238 84Z", a)
    rock = "M-212 84L-136 20L-104 4L-92 -112H92L104 4L136 20L212 84Z"
    return (sun + path(rock, b, f' stroke="{c}" stroke-width="22" stroke-linejoin="round"') + line("M-96 2H96" + ("" if small else "M-46 -78V-28M0 -78V-28M46 -78V-28"), c, 13)
            + path("M-252 84H252V112H-252Z", c) + line("M-206 132H206M-164 176H164M-100 220H100", a, 20))


def waves(ys, colour, w=18):
    return "".join(line(f"M{-4 * s} {y}" + f"q{s / 2:g} -26 {s} 0t{s} 0" * 4, colour, w) for y, s in ys)


def cascadia(a, b, c, small):
    """The volcano's snow in the main colour, its rock in the second, and the sea."""
    return (path("M-236 92L-60 -186L-26 -204L0 -192L30 -206L60 -186L236 92Z", b) + path("M-60 -186L-26 -204L0 -192L30 -206L60 -186L142 -56L96 -76L60 -14L22 -66L-14 6L-48 -58L-84 -16L-104 -74L-142 -56Z", a,
            f' stroke="{c}" stroke-width="13" stroke-linejoin="round"') + waves(((142, 54), (190, 43), (232, 24)), a))


def pacifica(a, b, c, small):
    spikes = "".join(turned(t, path("M-26 -200L0 -255L26 -200Z", a)) for t in range(0, 360, 20))
    toes = ((-118, -10, -30), (-63, -64, -13), (0, -82, 0), (63, -64, 13), (118, -10, 30))
    paw = "".join(f'<g transform="translate({x} {y}) rotate({t})">{oval(0, 0, 27, 36, c)}{path("M-15 -46Q-12 -80 3 -94Q14 -76 15 -46Q0 -54 -15 -46Z", c)}</g>' for x, y, t in toes)
    return spikes + dot(0, 0, 208, a) + paw + path("M-108 86C-110 34 -54 6 0 6C54 6 110 34 108 86C106 130 62 148 30 132C12 124 -12 124 -30 132C-62 148 -106 130 -108 86Z", c)


def alaska(a, b, c, small):
    """The Big Dipper and the North Star, over mountains where there is room."""
    places = ((-226, -42), (-146, -88), (-66, -40), (14, 26), (16, 132), (134, 142), (138, 34))
    sky = "".join(art.star(x, y, 46 if small else 42, a) for x, y in places) + art.star(142, -130, 96, b)
    if small:
        return f'<g transform="translate(26 -4) scale(.94)">{sky}</g>'
    land = path("M-202 156L-146 124L-92 164L0 118L92 164L146 124L202 156A256 256 0 0 1 -202 156Z", a)
    return f'<g transform="translate(-4 -52) scale(.8)">{sky}</g>' + land + line("M-104 200H104M-54 228H54", c, 11)


def hawaii(a, b, c, small):
    """The kalo's three leaves on their stalks."""
    half = "M0 -92C40 -190 128 -216 168 -158C186 -128 182 -100 190 -70C196 -34 178 -10 172 24C160 70 126 96 104 130C72 168 34 196 0 230Z"
    veins = "M0 -76V176M0 -76Q66 -130 118 -150M0 -76Q90 -66 142 -40M0 -76Q60 0 92 74"

    def leaf(fill, w):
        return mirrored(line(half[:-1], c, w)) + mirrored(path(half, fill)) + line("M0 -90V222", fill, 4) + mirrored(line(veins, c, w * .8))
    stalks = line("M-10 226C-34 150 -120 130 -168 44M10 226C34 150 120 130 168 44M0 226V40", a, 18)
    return (stalks + "".join(f'<g transform="translate({x} 16) rotate({t}) scale(.5)">{leaf(b, 26)}</g>' for x, t in ((-158, 20), (158, -20)))
            + f'<g transform="translate(0 -74) scale(.84)">{leaf(a, 17)}</g>')


def boriken(a, b, c, small):
    """The coqui from above."""
    def toes(x, y, *to):
        return "".join(line(f"M{x} {y}L{p} {q}", a, 13) + dot(p, q, 16, a) for p, q in to)
    limbs = (toes(146, -118, (104, -158), (142, -192), (190, -166)) + line("M50 -62Q96 -58 124 -40Q140 -76 146 -116", a, 32)
             + toes(168, 182, (194, 138), (226, 176), (200, 222)) + line("M110 146Q140 168 168 182", a, 28) + line("M30 100Q92 84 150 54Q134 104 108 146", a, 40))
    half = "M0 -204C38 -204 68 -186 80 -152C88 -126 80 -104 70 -84C84 -44 84 10 70 54C58 100 32 134 0 140Z"
    body = mirrored(line(half[:-1], c, 24)) + mirrored(path(half, a)) + path("M-4 -200H4V136H-4Z", a)
    marks = mirrored(dot(48, -152, 17, c)) + line("M-40 -78L0 -42L40 -78M-34 0L0 30L34 0M-26 70L0 92L26 70", c, 14)
    return f'<g transform="translate(0 -4) scale(.88)">{mirrored(limbs)}{body}{marks}</g>'


# Each symbol with its badge's two colours, and the ground where it isn't the flag's own.
MARKS = {
    "national": (national, GOLD, RED, flag.BLACK), "party": (party, GOLD, GOLD, RED), "army": (army, GOLD, GOLD, flag.OLIVE), "navy": (navy, GOLD, GOLD, flag.NAVY),
    "new-england": (new_england, "#86BC76", "#C08A55"), "mid-atlantic": (keystone, GOLD, GOLD), "new-dixie": (magnolia, "#FFFDF6", "#86B277"),
    "appalachia": (appalachia, "#DDE3E7", "#7FA08F"), "greater-florida": (florida, GOLD, GOLD), "great-lakes": (foundry, GOLD, "#B4BEC6"),
    "great-plains": (heartland, GOLD, "#C4382E"), "greater-texas": (texas, WHITE, WHITE), "vermilion": (vermilion, "#EDBB55", "#C4622D"),
    "cascadia": (cascadia, WHITE, "#6FA3B8"), "pacifica": (pacifica, GOLD, GOLD), "alaska": (alaska, WHITE, GOLD),
    "hawaii": (hawaii, "#8CC874", "#5FA058"), "puerto-rico": (boriken, GOLD, GOLD),
}
FIELDS = {slug: field for slug, _, _, field in art.REPUBLICS}


def save(name, title, size, body, width):
    svg = f"""<?xml version="1.0" encoding="UTF-8"?>
<!-- SPDX-License-Identifier: GPL-3.0-or-later  branding/plain-marks.py -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" width="{size}" height="{size}">
  <title>{title}</title>
  {body}
</svg>
"""
    src = os.path.join(flag.HERE, "src", f"{name}.svg")
    with open(src, "w", encoding="utf-8") as f:
        f.write(svg)
    subprocess.run(["rsvg-convert", "-w", str(width), src, "-o", os.path.join(flag.HERE, f"{name}.png")], check=True)


def inked(name, size, body):
    """A drawing in INK and PAPER as one colour on a clear ground."""
    return f'<mask id="{name}" maskUnits="userSpaceOnUse" x="0" y="0" width="{size}" height="{size}">{body}</mask>\n  <rect width="{size}" height="{size}" fill="#000000" mask="url(#{name})"/>'


# --- badges

def wheel(root, tip, hole, fill):
    """The flags' gear round (0, 0)."""
    return f'<g transform="translate({-flag.CX:g} {-flag.CY:g})">{flag.gear(root, tip, hole).replace(RED, fill)}</g>'


def badge(slug, title):
    """The gear, a little narrower than the flags', and the symbol, without the star on its top or the wreath."""
    draw, a, b, *field = MARKS[slug]
    c = field[0] if field else FIELDS[slug]
    edge = wheel(320, 370, 286, GOLD).replace("<path ", f'<path stroke="{GOLD}" stroke-width="26" stroke-linejoin="round" ') + dot(0, 0, 300, RED) + wheel(320, 370, 284, RED)
    ring = f'<circle r="276" fill="none" stroke="{GOLD}" stroke-width="14"/>' if slug == "party" else ""
    place = '<g transform="translate(400 400)">'
    save(f"badge-{slug}", title, 800, f'{place}{dot(0, 0, 306, c)}{edge}{dot(0, 0, 286, c)}{ring}{draw(a, b, c, True)}</g>', 512)
    save(f"badge-ink-{slug}", title + ", in one colour", 800, inked(f"badge-{slug}", 800, f"{place}{wheel(330, 384, 286, INK)}{draw(INK, INK, PAPER, True)}</g>"), 512)


# --- one-colour seals

# What is ink in the wreaths: the outline, the shaded side of everything, and the dark berries whole. The rest is paper.
SHADED = set("""#14160F #6C9A66 #5F9488 #5E8C86 #7C6337 #46714A #96823A #657332 #7A4E24 #5A7A3C #8F3F1C #3D6B62 #C48A2C #7F1E30 #B8334A #A32138 #6D1122 #4C7436 #C26A18
    #C9DB94 #8B7632 #5D4E22 #B07A28 #3B625F #5F7947 #5670A8 #384D7C #3F6E37 #B23A2E #7C221A #5B7739 #C9C3B2 #7A5A36 #C98E2C #648240 #56305F #5A3A1E
    #5E7A37 #5E8049 #B03A5B #7E3317 #6B7C36 #5C3A20 #6B4A2A #3F4A6B #2A3350 #5D7C45""".split())


def toned(body, ink):
    """A drawing of the seals' in INK and PAPER: <ink> says which colours are ink."""
    return re.sub(r"#[0-9A-Fa-f]{6}\b", lambda m: INK if ink(m[0]) else PAPER, body)


def ink_seal(slug, title, field, emblem, plants, blocks, motto, name, defs=""):
    """republic-seals.py's frame in one colour: a light ribbon with dark lettering, a dark gear and a plain symbol."""
    tall = (58, 68, 80)[len(name) - 1]
    mirror = '<g transform="scale(-1 1)">'

    def ribbon(body):
        return toned(body, lambda colour: colour != RED)

    def wreath(plant):
        # paper round the leaves; and needles, edged more finely, are ink with paper between them
        needle = f'stroke="{seals.EDGE}" stroke-width="2"'
        drawn = seals.branch(plant).replace(needle, needle.replace(seals.EDGE, PAPER).replace("2", "3"))
        clear = toned(drawn.replace('stroke-width="5"', 'stroke-width="24"').replace('stroke-width="3"', 'stroke-width="16"'), lambda colour: False)
        return clear + toned(drawn, SHADED.__contains__)
    (left, front_l), (right, front_r) = (map(ribbon, seals.winding(side, tall)) for side in blocks)
    burst = "".join(turned(f"{i * 360 / 44:.2f}", path("M0 0L-34 -900H34Z", INK)) for i in range(44))
    sun = (f'<clipPath id="disc-{slug}"><circle r="412"/></clipPath>{dot(0, 0, 418, PAPER)}<g clip-path="url(#disc-{slug})"><g transform="translate(0 330)">'
           f'{burst}{dot(0, 0, 166, PAPER)}{dot(0, 0, 150, INK)}{dot(0, 0, 140, PAPER)}</g></g><circle r="418" fill="none" stroke="{INK}" stroke-width="12"/>')
    top = "" if slug not in FIELDS else f'<g transform="translate(0 -322)">{dot(0, 0, 68, PAPER)}{dot(0, 0, 57, INK)}{dot(0, 0, 47, PAPER)}{art.star(0, 0, 45, INK)}</g>'
    hub = f'<g transform="scale(.93)">{dot(0, 0, 386, PAPER)}{wheel(322, 366, 274, INK)}{MARKS[slug][0](INK, INK, PAPER, False)}{top}</g>'
    words = ribbon(seals.foot(name, tall) + seals.said(motto[0], -1) + seals.said(motto[1], 1))
    body = (f'<g transform="translate({seals.CX} {seals.CY})">{sun}{hub}{left}{mirror}{right}</g>{wreath(plants[0])}{mirror}{wreath(plants[1])}</g>'
            f"{front_l}{mirror}{front_r}</g>{words}</g>")
    save(f"seal-ink-{slug}", title + ", in one colour", seals.W, inked(f"seal-{slug}", seals.W, body), seals.W)
    badge(slug, title.split(":")[0].replace("seal", "badge"))


def main():
    seals.main(ink_seal)


if __name__ == "__main__":
    main()
