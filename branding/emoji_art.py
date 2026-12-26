#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Crimson Banner OS's own emoji: enamel pins made of the deck's materials (DESIGN.md, "Emoji").

    python3 branding/emoji_art.py                  draws them all into assets/emoji/{code points}.png (136 × 128)
    python3 branding/emoji_art.py --sheet OUT.png  and one picture of them all, at 64, 32 and 20 px, to look at

Needs rsvg-convert (librsvg), and Pillow for the sheet. The results are committed. branding/emoji-font.py puts them into
the system's emoji font when the packages are built. Every one is a standard Unicode emoji, so what is typed reads
anywhere; here it is drawn our way. The hammer and sickle is the exception: Unicode has it as a plain symbol (U+262D). Faces are brass with a crimson mouth, hearts and signs glossy enamel, and things
are made of the same porcelain, chrome and paper as the app icons.
"""
import math
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from deck_art import DEFS, _lin, _rad, circle, path, rect  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "emoji")
INK = "#33180A"

# enamel in a colour: lit, itself, in shade, its dark edge
ENAMEL = {
    "crimson": ("#FF6A7A", "#D8142F", "#8C0A1E", "#4A0410"), "orange": ("#FFB36B", "#F07C1E", "#A84A08", "#5A2604"),
    "yellow": ("#FFEC8C", "#F2BF1D", "#B07C08", "#5E4004"), "green": ("#8FE3A0", "#2FA24C", "#146028", "#083214"),
    "blue": ("#8CC0FF", "#2B72D6", "#123F8C", "#071F48"), "purple": ("#CDA2FF", "#8240CC", "#4A1C84", "#260C48"),
    "black": ("#77777F", "#2A2A2F", "#0C0C0E", "#000000"), "white": ("#FFFFFF", "#ECECF1", "#B4B4BE", "#5C5C66"),
    "brown": ("#C99468", "#875030", "#4C2814", "#2A1408"), "pink": ("#FFD0DE", "#F583A8", "#BC4470", "#642038"),
    "sky": ("#D4F1FF", "#78C6EE", "#3484B0", "#18465E"), "grey": ("#DADAE0", "#9A9AA4", "#5E5E68", "#303036"),
}
# hands: the brass everyone starts with, then Unicode's five skin tones
TONES = {
    "": ("#FFE9A6", "#F0BC4A", "#B87C1E", "#5E3A0A"), "1F3FB": ("#FFEBDC", "#F5CDB0", "#C99272", "#6E4632"),
    "1F3FC": ("#F8DCBC", "#E3B48A", "#B07E54", "#5C3C22"), "1F3FD": ("#E2B48C", "#BC8558", "#865630", "#442812"),
    "1F3FE": ("#BC8560", "#8E5836", "#5C341A", "#2E180A"), "1F3FF": ("#8A6250", "#573628", "#321C12", "#180C06"),
}


def _material(name, c):
    return _rad(name, [(0, c[0]), (0.55, c[1]), (1, c[2])], cx=0.5, cy=0.42, r=0.68, fx=0.42, fy=0.2)


MORE = "".join([_material("e-" + n, c) for n, c in ENAMEL.items()] + [_material("t-" + n, c) for n, c in TONES.items()] + [
    _rad("face", [(0, "#FFF0B0"), (0.5, "#F6C545"), (0.86, "#DD9A26"), (1, "#B87416")], cx=0.5, cy=0.42, r=0.62, fx=0.45, fy=0.22),
    _rad("face-red", [(0, "#FF9A8C"), (0.5, "#DE2A36"), (0.86, "#B00E28"), (1, "#7E0A1C")], cx=0.5, cy=0.42, r=0.62, fx=0.45, fy=0.22),
    _lin("rim", [(0, "#FFF6D2"), (0.45, "#D9A840"), (0.55, "#8F6420"), (1, "#E8C468")]),
    _lin("mouth", [(0, "#5C0714"), (1, "#A80E28")]),
    _lin("tear", [(0, "#D4F1FF"), (1, "#3B9ADB")]),
    _lin("gloss", [(0, "#FFFFFF", 0.72), (1, "#FFFFFF", 0.04)]),
    _lin("flame", [(0, "#F0465A"), (0.55, "#E8243A"), (1, "#F58A1E")]),
    _lin("flame-in", [(0, "#FFC46B"), (1, "#FFF3B0")]),
])


# ───────────── faces ─────────────

def line(d, w=6, colour=INK):
    return path(d, "none", colour, w)


def ell(cx, cy, rx, ry, fill=INK, extra=""):
    return f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="{fill}"{extra}/>'


def turn(a, *parts, cx=64, cy=64):
    return f'<g transform="rotate({a} {cx} {cy})">{"".join(parts)}</g>'


def at(x, y, s, *parts):
    return f'<g transform="translate({x} {y}) scale({s})">{"".join(parts)}</g>'


def face(*features, red=False):
    return (circle(64, 64, 59, "#4A2A08" if not red else "#3A0410") + circle(64, 63.5, 57.5, "url(#rim)")
            + circle(64, 64, 53.5, "url(#face-red)" if red else "url(#face)", "#7A4C10" if not red else "#5A0614", 1.5)
            + ell(64, 31, 36, 17, "url(#gloss)", ' fill-opacity="0.75"') + "".join(features))


def eye(x, y=54, rx=6, ry=9):
    return ell(x, y, rx, ry) + circle(x - rx * 0.25, y - ry * 0.4, rx * 0.36, "#FFFFFF")


def eyes(y=54, rx=6, ry=9):
    return eye(44, y, rx, ry) + eye(84, y, rx, ry)


def arc(x, y=56, w=10, up=11):
    """A closed eye: happy when it arches up, asleep when down (up below 0)."""
    return line(f"M{x - w} {y} Q{x} {y - up * 1.5} {x + w} {y}")


def happy(y=57):
    return arc(44, y) + arc(84, y)


def grin(y=72, w=30, depth=30, teeth=True, tongue=True):
    """An open, laughing mouth."""
    d = f"M{64 - w} {y} Q64 {y + 5} {64 + w} {y} Q{64 + w - 2} {y + depth} 64 {y + depth} Q{64 - w + 2} {y + depth} {64 - w} {y}Z"
    s = path(d, "url(#mouth)", INK, 3)
    if tongue:
        s += ell(64, y + depth - 6, w * 0.45, 5.5, "#F0566A")
    if teeth:
        s += path(f"M{64 - w + 4} {y + 2} Q64 {y + 6.5} {64 + w - 4} {y + 2} L{64 + w - 7} {y + 9} Q64 {y + 13} {64 - w + 7} {y + 9}Z", "#FFFFFF")
    return s


def smile(y=78, w=22, deep=16):
    return line(f"M{64 - w} {y} Q64 {y + deep} {64 + w} {y}")


def frown(y=90, w=18, deep=14):
    return line(f"M{64 - w} {y} Q64 {y - deep} {64 + w} {y}")


def brows(inner, outer, y=38):
    return line(f"M32 {y + outer} L54 {y + inner}", 5) + line(f"M96 {y + outer} L74 {y + inner}", 5)


def blush():
    return ell(28, 74, 9, 6, "#E8243A", ' fill-opacity="0.38"') + ell(100, 74, 9, 6, "#E8243A", ' fill-opacity="0.38"')


HEART = "M64 112 C20 82 6 60 12 38 C18 16 48 12 64 36 C80 12 110 16 116 38 C122 60 108 82 64 112Z"
STAR = "M64 8 L80.5 45 L121 49.5 L91 77 L99.5 117 L64 96.5 L28.5 117 L37 77 L7 49.5 L47.5 45Z"


def pin(d, colour):
    """A shape in glossy enamel with a fine light edge."""
    return (path(d, f"url(#e-{colour})", ENAMEL[colour][3], 5) + path(d, f"url(#e-{colour})", "#FFFFFF", 1.2, ' stroke-opacity="0.45"'))


def heart(colour="crimson"):
    return pin(HEART, colour) + turn(-28, ell(36, 38, 15, 8, "url(#gloss)"), cx=36, cy=38) + turn(24, ell(90, 34, 9, 5, "url(#gloss)"), cx=90, cy=34)


def star(colour="yellow"):
    return pin(STAR, colour) + path("M64 16 L77 48 L108 52 Q64 66 20 52 L51 48Z", "url(#gloss)", extra=' fill-opacity="0.7"')


def mini(what, x, y, size):
    return at(x - size / 2, y - size / 2, size / 128, what)


def tear(x, y, s=1.0):
    return at(x, y, s, path("M0 0 C7 10 11 16 11 22 A11 11 0 0 1 -11 22 C-11 16 -7 10 0 0Z", "url(#tear)", "#1F5E8C", 1.5),
              ell(-4, 21, 2.4, 4.5, "#FFFFFF", ' fill-opacity="0.8"'))


def tongue_out(x=64, y=82):
    return path(f"M{x - 11} {y} L{x + 11} {y} L{x + 11} {y + 13} A11 11 0 0 1 {x - 11} {y + 13}Z", "#F0566A", "#8C0A1E", 2.5) + line(f"M{x} {y + 3} L{x} {y + 13}", 2, "#B01C34")


def shades():
    lens = "M{0} 44 L{1} 44 Q{1} 68 {2} 68 Q{0} 68 {0} 44Z"
    return (path(lens.format(24, 60, 42), "url(#glass)", "#000000", 3) + path(lens.format(68, 104, 86), "url(#glass)", "#000000", 3)
            + line("M14 45 L114 45", 6, "#0C0C0E") + path("M30 48 L44 48 L36 60Z", "url(#gloss)") + path("M74 48 L88 48 L80 60Z", "url(#gloss)"))


def sob():
    stream = "M{0} 60 L{1} 60 L{2} 108 Q{3} 116 {4} 104Z"
    return (path(stream.format(34, 54, 52, 38, 28), "url(#tear)", "#1F5E8C", 1.5) + path(stream.format(94, 74, 76, 90, 100), "url(#tear)", "#1F5E8C", 1.5)
            + arc(44, 56, 11, -6) + arc(84, 56, 11, -6))


def kiss():
    return line("M60 74 Q74 76 64 82 Q76 86 60 92", 5)


def halo():
    return ell(64, 14, 34, 9, "none", ' stroke="#8F6420" stroke-width="9"') + ell(64, 13, 34, 9, "none", ' stroke="#FFE9A6" stroke-width="5"')


def lashes_closed():
    return arc(44, 54, 10, -8) + arc(84, 54, 10, -8)


def letter_z(x, y, s):
    d = f"M{x} {y} L{x + s} {y} L{x} {y + s} L{x + s} {y + s}"
    return line(d, 9, "#071F48") + line(d, 5, "#8CC0FF")


def rolled():
    return "".join(circle(x, 52, 14, "url(#porcelain)", INK, 2.5) + circle(x + 1, 44, 6, INK) for x in (44, 84))


def teeth_box():
    return rect(36, 76, 56, 20, 9, "#FFFFFF", INK, 3.5) + line("M37 86 L91 86", 2) + "".join(line(f"M{x} 77 L{x} 95", 2) for x in (50, 64, 78))


def glasses():
    return ("".join(circle(x, 54, 17, "#FFFFFF", "#141417", 5, ' fill-opacity="0.45"') for x in (43, 85)) + line("M60 52 Q64 49 68 52", 5, "#141417") + eyes(55, 5, 7))


def party():
    hat = path("M70 34 L112 4 L104 54Z", "url(#e-crimson)", ENAMEL["crimson"][3], 3) + line("M84 26 L104 42", 5, "#FFE9A6") + circle(112, 7, 7, "url(#e-yellow)", ENAMEL["yellow"][3], 1.5)
    bits = "".join(turn(a, rect(x, y, 9, 5, 1.5, f"url(#e-{c})"), cx=x, cy=y) for a, x, y, c in ((30, 10, 16, "blue"), (-20, 30, 6, "crimson"), (60, 114, 92, "green"), (10, 6, 104, "purple"), (-40, 104, 112, "yellow")))
    horn = path("M68 82 L104 92 L100 104 L66 92Z", "url(#e-blue)", ENAMEL["blue"][3], 2.5)
    return hat, horn + bits


def thinking():
    hand = path("M30 126 Q22 104 34 94 L62 90 Q72 90 70 97 Q68 102 56 102 L74 104 Q82 106 78 113 L72 124 Q66 128 52 128Z", "url(#t-)", TONES[""][3], 3)
    return line("M30 40 Q42 30 54 38", 5) + line("M74 36 L96 36", 5) + eyes(54) + line("M50 82 Q66 74 82 80") + hand


def steam():
    puff = "M{0} 88 Q{1} 82 {2} 92 Q{3} 100 {4} 104 Q{5} 112 {6} 104 Q{7} 96 {0} 88Z"
    return (path(puff.format(48, 38, 28, 12, 10, 20, 34, 46), "url(#porcelain)", "#5C5C66", 2)
            + path(puff.format(80, 90, 100, 116, 118, 108, 94, 82), "url(#porcelain)", "#5C5C66", 2))


def pleading():
    s = line("M34 36 Q42 30 52 32", 4) + line("M94 36 Q86 30 76 32", 4)
    for x in (42, 86):
        s += circle(x, 58, 16, INK) + circle(x - 5, 52, 5.5, "#FFFFFF") + circle(x + 6, 65, 3, "#FFFFFF") + ell(x, 69, 9, 3.5, "#9A5A20")
    return s + frown(92, 10, 8)


HAT, HORN = party()
FACES = {
    "1F600": face(eyes(50), grin()), "1F603": face(eyes(48, 7, 11), grin(70, 32, 33)), "1F604": face(happy(), grin(70, 32, 33)),
    "1F601": face(happy(), rect(33, 72, 62, 22, 11, "#FFFFFF", INK, 3.5) + line("M34 83 L94 83", 2) + "".join(line(f"M{x} 73 L{x} 93", 2) for x in (48, 64, 80))),
    "1F606": face(line("M34 46 L52 54 L34 62"), line("M94 46 L76 54 L94 62"), grin(70, 32, 33)),
    "1F605": face(happy(), grin(70, 32, 33)) + tear(108, 16, 1.0),
    "1F602": face(happy(54), grin(68, 32, 34)) + turn(35, tear(20, 62, 1.1), cx=20, cy=62) + turn(-35, tear(108, 62, 1.1), cx=108, cy=62),
    "1F923": turn(-24, face(line("M34 46 L52 54 L34 62"), line("M94 46 L76 54 L94 62"), grin(68, 32, 34)) + tear(18, 58, 1.0) + tear(110, 58, 1.0)),
    "1F642": face(eyes(), smile()), "1F643": face(turn(180, eyes(), smile())), "1F609": face(eye(44), arc(84, 57), smile()),
    "1F60A": face(happy(), blush(), smile()), "1F607": face(happy(60), smile(82)) + halo(),
    "1F970": face(happy(), blush(), smile()) + mini(heart(), 18, 28, 32) + mini(heart(), 110, 40, 28) + mini(heart(), 100, 108, 34),
    "1F60D": face(mini(heart(), 42, 52, 40), mini(heart(), 86, 52, 40), grin(76, 26, 26)),
    "1F929": face(mini(star(), 42, 50, 42), mini(star(), 86, 50, 42), grin(76, 28, 26)),
    "1F618": face(eye(44), arc(84, 57), kiss()) + mini(heart(), 98, 90, 36), "1F619": face(happy(), kiss()),
    "1F60B": face(happy(), smile(76, 26, 18), turn(-14, tongue_out(76, 83), cx=76, cy=83)),
    "1F61B": face(eyes(50), smile(74, 26, 12), tongue_out(64, 80)), "1F61C": face(eye(44, 50, 8, 11), arc(84, 54), smile(74, 26, 12), tongue_out(64, 80)),
    "1F61D": face(line("M34 44 L52 52 L34 60"), line("M94 44 L76 52 L94 60"), smile(74, 26, 12), tongue_out(64, 80)),
    "1F914": face() + thinking(), "1F610": face(eyes(), line("M44 86 L84 86")), "1F611": face(line("M33 55 L55 55"), line("M73 55 L95 55"), line("M44 86 L84 86")),
    "1F636": face(eyes(60)), "1F60F": face(eyes(56, 6, 6), brows(-1, -1, 41), line("M50 86 Q74 90 88 74")),
    "1F612": face(line("M32 48 L54 48"), line("M74 48 L96 48"), ell(38, 56, 6, 6), ell(80, 56, 6, 6), frown(88, 16, 8)),
    "1F644": face(rolled(), line("M50 90 L78 90")), "1F62C": face(eyes(52), teeth_box()),
    "1F614": face(lashes_closed(), brows(-4, 3, 40), line("M50 88 L78 88")), "1F60C": face(lashes_closed(), smile()),
    "1F634": face(lashes_closed(), ell(60, 88, 9, 10, "url(#mouth)", f' stroke="{INK}" stroke-width="3"')) + letter_z(78, 24, 14) + letter_z(98, 4, 20),
    "1F60E": face(shades(), smile(82, 22, 14)), "1F913": face(glasses(), smile(80), rect(56, 86, 16, 11, 2, "#FFFFFF", INK, 2) + line("M64 87 L64 96", 1.5)),
    "1F973": HAT + face(happy()) + HAT + HORN, "1F615": face(eyes(), line("M48 90 Q62 78 82 82")),
    "1F641": face(eyes(), frown()), "1F61F": face(eyes(56), brows(-5, 3, 38), frown()),
    "1F62E": face(eyes(50), ell(64, 88, 12, 15, "url(#mouth)", f' stroke="{INK}" stroke-width="3"')),
    "1F632": face(eyes(48, 8, 11), brows(-6, -4, 32), ell(64, 88, 18, 19, "url(#mouth)", f' stroke="{INK}" stroke-width="3"'), rect(52, 72, 24, 7, 3, "#FFFFFF")),
    "1F622": face(eyes(56), brows(-5, 3, 38), frown(92)) + tear(36, 66, 1.05),
    "1F62D": face(sob(), brows(-5, 3, 38), ell(64, 90, 17, 15, "url(#mouth)", f' stroke="{INK}" stroke-width="3"')),
    "1F97A": face(pleading()), "1F624": face(arc(44, 52, 10, -5), arc(84, 52, 10, -5), brows(5, -4, 38), frown(86, 14, 6)) + steam(),
    "1F620": face(eyes(58, 6, 7), brows(7, -4, 40), frown(94)), "1F621": face(eyes(58, 6, 7), brows(7, -4, 40), frown(94), red=True),
}


# ───────────── hands ─────────────

def fist(t):
    f, edge = f"url(#t-{t})", TONES[t][3]
    s = path("M40 84 L92 84 L88 125 L44 125Z", f, edge, 4) + rect(38, 106, 54, 19, 5, "url(#e-crimson)", ENAMEL["crimson"][3], 3)
    s += rect(20, 30, 88, 64, 24, f, edge, 4)
    s += "".join(rect(21 + i * 21.5, 8 + (0, -3, -2, 3)[i], 22, 47, 10.5, f, edge, 3.5) + ell(32 + i * 21.5, 17 + (0, -3, -2, 3)[i], 6, 4, "url(#gloss)") for i in range(4))
    return s + turn(-10, rect(20, 56, 66, 24, 12, f, edge, 3.5) + ell(72, 63, 9, 4, "url(#gloss)"), cx=50, cy=68)


def thumb(t):
    f, edge = f"url(#t-{t})", TONES[t][3]
    s = path("M36 58 C52 48 56 32 56 16 C56 4 76 4 78 20 C79 32 76 42 73 50 L104 50 Q112 52 112 60 L104 108 Q100 116 90 116 L36 112Z", f, edge, 4)
    s += "".join(rect(76 - i * 1.5, 48 + i * 17, 40 - i * 2, 18, 9, f, edge, 3) + ell(102 - i * 3, 53 + i * 17, 8, 3, "url(#gloss)") for i in range(4))
    return s + rect(8, 52, 30, 66, 7, "url(#e-crimson)", ENAMEL["crimson"][3], 4) + rect(12, 55, 22, 22, 5, "url(#gloss)", extra=' fill-opacity="0.6"') + ell(66, 16, 6, 5, "url(#gloss)")


HANDS = {}
for tone in TONES:
    end = "-" + tone if tone else ""
    HANDS["270A" + end] = fist(tone)
    HANDS["1F44D" + end] = thumb(tone)
    HANDS["1F44E" + end] = f'<g transform="translate(0 128) scale(1 -1)">{thumb(tone)}</g>'


# ───────────── hearts, signs and things ─────────────

def sign(mark, colour):
    return circle(64, 64, 58, ENAMEL[colour][3]) + circle(64, 64, 55, f"url(#e-{colour})", "#FFFFFF", 1.5, ' stroke-opacity="0.5"') + ell(64, 31, 38, 18, "url(#gloss)", ' fill-opacity="0.6"') + mark


def bang(x, colour, y=0):
    d = f"M{x - 11} 14 Q{x} 6 {x + 11} 14 L{x + 7} 78 Q{x} 84 {x - 7} 78Z"
    return pin(d, colour) + circle(x, 106, 12, f"url(#e-{colour})", ENAMEL[colour][3], 2.5) + ell(x - 2, 24, 4, 11, "url(#gloss)")


def broken():
    return heart() + path("M64 34 L52 54 L72 68 L56 84 L64 114", "none", "#FFF2F2", 9) + path("M64 34 L52 54 L72 68 L56 84 L64 114", "none", "#4A0410", 5)


def flame():
    d = "M66 6 C70 30 104 44 106 80 C108 106 88 122 64 122 C38 122 20 104 22 78 C23 62 32 52 38 40 C42 50 46 54 52 56 C50 36 54 18 66 6Z"
    i = "M66 62 C68 74 86 80 86 98 C86 112 76 119 64 119 C52 119 42 111 43 97 C44 86 56 80 66 62Z"
    return path(d, "url(#flame)", "#5A0614", 4) + path("M66 14 C70 34 98 48 100 74 C88 52 66 50 60 40Z", "url(#gloss)", extra=' fill-opacity="0.5"') + path(i, "url(#flame-in)")


def flag():
    return (rect(22, 8, 9, 114, 4.5, "url(#chrome-h)", "#303036", 2) + path("M31 16 C52 6 70 28 114 16 L102 42 L114 70 C74 82 54 60 31 72Z", "url(#e-crimson)", ENAMEL["crimson"][3], 4)
            + path("M33 20 C54 12 70 32 108 21 L104 32 C70 42 54 24 33 34Z", "url(#gloss)", extra=' fill-opacity="0.55"') + circle(26.5, 9, 7, "url(#brass)", "#5E3A0A", 2))


def bulb():
    d = "M64 6 C36 6 20 27 22 49 C24 68 42 74 44 92 L84 92 C86 74 104 68 106 49 C108 27 92 6 64 6Z"
    return (path(d, "url(#e-yellow)", ENAMEL["yellow"][3], 4) + line("M52 90 L48 56 L64 64 L80 56 L76 90", 3.5, "#8F4A08") + turn(-24, ell(44, 32, 12, 18, "url(#gloss)"), cx=44, cy=32)
            + rect(44, 90, 40, 24, 5, "url(#chrome)", "#303036", 3) + line("M46 98 L82 98", 2, "#5E5E68") + line("M46 106 L82 106", 2, "#5E5E68") + rect(54, 114, 20, 9, 4, "url(#plastic)", "#000000", 1.5))


def lock(open_=False):
    bow = "M38 60 L38 38 A26 26 0 0 1 90 38 L90 " + ("46" if open_ else "60")
    return (path(bow, "none", "#303036", 17) + path(bow, "none", "#D4D4DC", 11) + path(bow, "none", "#FFFFFF", 3, ' stroke-opacity="0.7"') + rect(22, 56, 84, 64, 13, "url(#brass)", "#5E3A0A", 4)
            + rect(26, 59, 76, 24, 10, "url(#gloss)", extra=' fill-opacity="0.6"') + circle(64, 84, 9, INK) + rect(60, 86, 8, 20, 3, INK))


def key():
    return turn(45, path("M56 60 L72 60 L72 122 L92 122 L92 108 L82 108 L82 98 L92 98 L92 86 L72 86", "url(#brass)", "#5E3A0A", 4), circle(64, 32, 28, "url(#brass)", "#5E3A0A", 4),
                circle(64, 26, 10, "#141417", "#5E3A0A", 2), ell(50, 22, 5, 12, "url(#gloss)"), cx=64, cy=64)


def megaphone():
    return turn(-14, path("M30 82 L46 82 L52 114 Q44 122 36 114Z", "url(#plastic)", "#000000", 3), path("M22 44 L46 44 L102 14 L102 106 L46 84 L22 84 Q10 82 10 64 Q10 46 22 44Z", "url(#e-crimson)", ENAMEL["crimson"][3], 4),
                path("M24 48 L48 48 L98 22 L98 44 L48 58 L16 58Q16 50 24 48Z", "url(#gloss)", extra=' fill-opacity="0.55"'), ell(103, 60, 13, 47, "url(#porcelain)", ' stroke="#5C5C66" stroke-width="3"'), ell(104, 60, 6, 26, "url(#bezel)"))


def hammer(angle=45):
    return turn(angle, rect(56, 34, 16, 90, 7, "url(#walnut)", "#2A1408", 3.5), path("M28 12 L86 12 Q104 14 110 32 Q98 28 86 38 L28 38 Q22 38 22 32 L22 18 Q22 12 28 12Z", "url(#chrome)", "#303036", 3.5))


def hammer_and_sickle():
    # the classic emblem's proportions, on a grid of 612
    edge = "#5E3A0A"
    blade = "M214 74 C330 48 440 82 500 160 C572 252 576 370 500 458 C428 542 310 556 224 508 C198 494 178 474 162 456 L178 427 C264 482 350 482 408 442 C430 428 442 418 452 404 C500 340 500 250 456 180 C408 106 318 78 214 74Z"
    grip = "M114 406 L139 386 L156 400 C172 396 186 412 180 428 C174 446 160 460 150 476 C136 496 122 520 106 532 C82 548 50 524 56 494 C60 476 72 466 84 456 L130 422Z"
    tool = "M108 246 L229 133 L313 139 L334 159 L270 223 L545 505 C552 522 520 552 504 543 L234 260 L176 314Z"
    return at(-10.7, -10, 0.244, path(blade, "url(#brass)", edge, 17), path("M330 84 C440 110 520 200 524 300", "none", "#FFF6D2", 13),
              path(grip, "url(#brass)", edge, 17), path("M128 440 C110 460 84 474 80 498", "none", "#FFF6D2", 12),
              path(tool, "url(#brass)", edge, 17), path("M126 246 L234 146 L308 151 L318 160 L272 178 L150 270Z", "url(#gloss)"),
              path("M262 240 L520 506", "none", "#FFF6D2", 9, ' stroke-opacity="0.7"'))


def wrench():
    return turn(-45, path("M54 48 L74 48 L74 112 Q74 124 64 124 Q54 124 54 112Z", "url(#steel)", "#303036", 3.5), path("M46 4 L46 24 L64 34 L82 24 L82 4 Q100 16 96 36 Q90 54 64 56 Q38 54 32 36 Q28 16 46 4Z", "url(#chrome)", "#303036", 3.5))


def gear():
    pts = []
    for i in range(8):
        for da, r in ((-15, 44), (-10, 59), (10, 59), (15, 44)):
            a = math.radians(i * 45 + da)
            pts.append(f"{64 + r * math.sin(a):.1f} {64 - r * math.cos(a):.1f}")
    return path("M" + " L".join(pts) + "Z", "url(#chrome)", "#303036", 4) + circle(64, 64, 32, "url(#silver)", "#5E5E68", 2) + circle(64, 64, 16, "url(#dome-red)", "#4A0410", 3) + ell(64, 57, 8, 4, "url(#gloss)")


def factory():
    smoke = "".join(circle(x, y, r, "url(#porcelain)", "#5C5C66", 1.5) for x, y, r in ((52, 13, 9), (66, 10, 7), (36, 20, 7)))
    return (smoke + path("M20 30 L38 30 L41 80 L17 80Z", "url(#e-crimson)", ENAMEL["crimson"][3], 3.5) + path("M8 120 L8 74 L44 74 L44 56 L78 74 L78 56 L120 76 L120 120Z", "url(#porcelain)", "#34343A", 4)
            + "".join(rect(18 + i * 26, 88, 16, 14, 2.5, "url(#e-yellow)", "#34343A", 2.5) for i in range(4)))


def wheat():
    s = line("M64 126 L64 30", 7, "#5E4004") + line("M64 126 L64 30", 4, "#E9BE4E")
    for i in range(4):
        y = 40 + i * 21
        for side in (-1, 1):
            s += turn(side * 34, ell(64 + side * 20, y, 9.5, 17, "url(#brass)", ' stroke="#5E3A0A" stroke-width="3"') + ell(62 + side * 20, y - 6, 3, 7, "url(#gloss)"), cx=64 + side * 14, cy=y + 8)
    return s + ell(64, 20, 9.5, 17, "url(#brass)", ' stroke="#5E3A0A" stroke-width="3"')


def rose():
    return (line("M64 60 Q70 92 62 124", 9, "#083214") + line("M64 60 Q70 92 62 124", 5, "#2FA24C") + path("M66 98 Q82 74 108 84 Q98 106 66 100Z", "url(#e-green)", ENAMEL["green"][3], 3)
            + path("M64 92 Q46 70 22 80 Q32 102 64 96Z", "url(#e-green)", ENAMEL["green"][3], 3) + path("M28 26 Q46 30 64 8 Q82 30 100 26 Q106 72 64 76 Q22 72 28 26Z", "url(#e-crimson)", ENAMEL["crimson"][3], 4)
            + line("M30 34 Q44 62 64 74 Q84 62 98 34", 3, "#5A0614") + line("M46 28 Q64 52 82 28 M54 24 Q64 34 74 24", 3, "#5A0614") + ell(44, 40, 6, 10, "url(#gloss)", ' fill-opacity="0.6"'))


def book():
    return (path("M6 26 L64 34 L122 26 L122 108 L64 118 L6 108Z", "url(#leather)", "#3A0410", 4) + path("M64 32 Q40 14 12 20 L12 100 Q42 96 64 110Z", "url(#paper)", "#6B5B38", 2.5) + path("M64 32 Q88 14 116 20 L116 100 Q86 96 64 110Z", "url(#paper)", "#6B5B38", 2.5)
            + "".join(line(f"M22 {y} Q40 {y - 3} 54 {y + 5}", 4, "#A89A78") + line(f"M106 {y} Q88 {y - 3} 74 {y + 5}", 4, "#A89A78") for y in (38, 53, 68, 83)))


def memo():
    return (rect(18, 10, 78, 110, 7, "url(#paper-w)", "#34343A", 4) + "".join(rect(30, y, w, 6, 3, "#A4A4AE") for y, w in ((30, 52), (46, 46), (62, 52), (78, 28)))
            + turn(38, rect(82, 34, 18, 66, 2, "url(#e-crimson)", ENAMEL["crimson"][3], 3), rect(82, 22, 18, 14, 4, "url(#chrome)", "#303036", 3), path("M82 100 L100 100 L91 120Z", "url(#maple)", "#2A1408", 3), cx=91, cy=70))


def calendar():
    return (rect(12, 18, 104, 102, 12, "url(#paper-w)", "#34343A", 4) + path("M12 48 L12 30 Q12 18 24 18 L104 18 Q116 18 116 30 L116 48Z", "url(#e-crimson)", ENAMEL["crimson"][3], 3)
            + "".join(rect(x, 8, 9, 22, 4.5, "url(#chrome-h)", "#303036", 2) for x in (34, 85)) + "".join(rect(24 + c * 21, 58 + r * 20, 14, 13, 3, "url(#e-crimson)" if (r, c) == (1, 2) else "#C4C4CC") for r in range(3) for c in range(4)))


def sun():
    rays = "".join(turn(i * 45, path("M54 24 L64 3 L74 24Z", "url(#e-orange)", ENAMEL["orange"][3], 3)) for i in range(8))
    return rays + circle(64, 64, 37, "url(#e-yellow)", ENAMEL["yellow"][3], 4) + ell(64, 45, 23, 11, "url(#gloss)")


CLOUD = "M34 100 C10 100 6 70 28 65 C26 38 62 28 74 50 C94 40 112 56 106 72 C124 78 118 100 100 100Z"


def rainbow():
    s = path("M12 100 A52 52 0 0 1 116 100", "none", "#34343A", 50)
    for i, c in enumerate(("#D8142F", "#F07C1E", "#F2BF1D", "#2FA24C", "#2B72D6", "#8240CC")):
        r = 52 + 19 - i * 7.6
        s += path(f"M{64 - r:.1f} 100 A{r:.1f} {r:.1f} 0 0 1 {64 + r:.1f} 100", "none", c, 8).replace("round", "butt", 1)
    return f'<g transform="translate(6.4 6) scale(0.9)">{s}</g>' + "".join(f'<g transform="translate({x} 72) scale(0.42)">{path(CLOUD, "url(#porcelain)", "#5C5C66", 7)}</g>' for x in (2, 74))


def hundred():
    marks = "M20 34 L32 24 L32 78 M54 24 Q40 24 40 51 Q40 78 54 78 Q68 78 68 51 Q68 24 54 24Z M94 24 Q80 24 80 51 Q80 78 94 78 Q108 78 108 51 Q108 24 94 24Z"
    under = "M18 98 Q64 86 112 92 M34 114 Q66 102 98 108"
    return turn(-8, line(marks, 17, "#4A0410") + line(under, 13, "#4A0410") + line(marks, 11, "#E8243A") + line(under, 7, "#E8243A") + line("M29 26 L30 40 M46 38 Q49 29 54 28 M86 38 Q89 29 94 28", 3, "#FFB8C0"))


def coffee():
    return (line("M44 34 Q36 24 44 16 Q50 10 46 4 M66 34 Q58 24 66 16 Q72 10 68 4", 6, "#8A8A94") + line("M94 58 Q120 54 116 76 Q112 92 90 90", 14, "#5C5C66") + line("M94 58 Q120 54 116 76 Q112 92 90 90", 8, "#ECECF1")
            + ell(56, 114, 52, 10, "url(#porcelain)", ' stroke="#5C5C66" stroke-width="3"') + path("M14 46 L98 46 Q98 108 70 108 L42 108 Q14 108 14 46Z", "url(#porcelain)", "#5C5C66", 4)
            + ell(56, 47, 40, 9, "#4A2814", ' stroke="#B9B9C2" stroke-width="3"') + path("M15 66 L97 66 L95 78 L17 78Z", "url(#red)"))


def looking():
    return "".join(ell(x, 64, 25, 40, "url(#porcelain)", ' stroke="#34343A" stroke-width="4"') + ell(x - 7, 70, 12, 19, INK) + circle(x - 11, 62, 5, "#FFFFFF") for x in (35, 93))


def bubble():
    return path("M64 12 C98 12 120 32 120 58 C120 84 98 102 64 102 C56 102 50 101 44 99 L18 118 L24 90 C12 80 8 70 8 58 C8 32 30 12 64 12Z", "url(#porcelain)", "#34343A", 4) + "".join(circle(x, 58, 8, "url(#dome-red)", "#4A0410", 1.5) for x in (38, 64, 90))


def spark(x, y, r):
    q = r * 0.16
    return path(f"M{x} {y - r} Q{x + q} {y - q} {x + r} {y} Q{x + q} {y + q} {x} {y + r} Q{x - q} {y + q} {x - r} {y} Q{x - q} {y - q} {x} {y - r}Z", "url(#e-yellow)", ENAMEL["yellow"][3], 4)


def trophy():
    return (line("M34 24 Q10 22 14 44 Q18 62 42 62 M94 24 Q118 22 114 44 Q110 62 86 62", 11, "#5E3A0A") + line("M34 24 Q10 22 14 44 Q18 62 42 62 M94 24 Q118 22 114 44 Q110 62 86 62", 6, "#E8C468")
            + path("M56 74 L72 74 L76 102 L52 102Z", "url(#brass)", "#5E3A0A", 3.5) + path("M30 8 L98 8 Q100 80 64 82 Q28 80 30 8Z", "url(#brass)", "#5E3A0A", 4) + ell(46, 34, 6, 20, "url(#gloss)")
            + rect(34, 100, 60, 22, 5, "url(#plastic)", "#000000", 3) + f'<g transform="translate(47 22) scale(0.27)">{path(STAR, "url(#dome-red)", "#4A0410", 6)}</g>')


def bell():
    return (circle(64, 108, 13, "url(#dome-red)", "#4A0410", 3) + circle(64, 12, 8, "url(#brass)", "#5E3A0A", 3) + path("M64 14 C36 14 30 40 30 62 C30 82 22 88 14 98 L114 98 C106 88 98 82 98 62 C98 40 92 14 64 14Z", "url(#brass)", "#5E3A0A", 4)
            + ell(48, 46, 7, 22, "url(#gloss)") + line("M24 88 L104 88", 3, "#8F6420"))


def burst():
    def pts(n, a, b, turn_=0):
        return "M" + " L".join(f"{64 + r * math.sin(t):.1f} {64 - r * math.cos(t):.1f}" for i in range(2 * n) for r, t in [((a if i % 2 == 0 else b), math.pi * i / n + turn_)]) + "Z"
    return path(pts(10, 60, 36), "url(#e-crimson)", ENAMEL["crimson"][3], 4) + path(pts(10, 42, 25, 0.1), "url(#e-orange)") + path(pts(10, 27, 16), "url(#flame-in)")


def rocket():
    return turn(45, path("M52 98 L64 126 L76 98Z", "url(#flame-in)", "#A84A08", 3), path("M44 62 L22 88 L26 104 L46 94Z M84 62 L106 88 L102 104 L82 94Z", "url(#e-crimson)", ENAMEL["crimson"][3], 3.5),
                path("M64 2 C90 22 92 64 82 98 L46 98 C36 64 38 22 64 2Z", "url(#porcelain)", "#34343A", 4), path("M64 2 C75 10 82 22 85 34 L43 34 C46 22 53 10 64 2Z", "url(#e-crimson)", ENAMEL["crimson"][3], 3),
                circle(64, 56, 12, "url(#lens)", "#8F8F99", 5), ell(60, 52, 4, 3, "#FFFFFF", ' fill-opacity="0.7"'))


def skull():
    return (path("M64 6 C28 6 10 30 12 58 C13 74 22 82 30 86 L32 106 Q34 114 42 114 L86 114 Q94 114 96 106 L98 86 C106 82 115 74 116 58 C118 30 100 6 64 6Z", "url(#porcelain)", "#34343A", 4)
            + ell(42, 60, 15, 17, INK) + ell(86, 60, 15, 17, INK) + circle(42, 63, 4.5, "#E8243A") + circle(86, 63, 4.5, "#E8243A") + path("M64 74 L72 88 L56 88Z", INK) + "".join(line(f"M{x} 98 L{x} 112", 3.5) for x in (50, 64, 78)) + ell(64, 24, 32, 11, "url(#gloss)"))


def robot():
    return (line("M64 26 L64 12", 5, "#5E5E68") + circle(64, 11, 8, "url(#dome-red)", "#4A0410", 2) + rect(4, 54, 14, 34, 5, "url(#e-crimson)", ENAMEL["crimson"][3], 3) + rect(110, 54, 14, 34, 5, "url(#e-crimson)", ENAMEL["crimson"][3], 3)
            + rect(16, 26, 96, 92, 18, "url(#chrome)", "#303036", 4) + rect(26, 40, 76, 34, 12, "url(#glass)", "#000000", 2.5) + circle(46, 57, 9, "#F02028") + circle(82, 57, 9, "#F02028") + ell(46, 53, 4, 2.5, "#FFFFFF", ' fill-opacity="0.8"') + ell(82, 53, 4, 2.5, "#FFFFFF", ' fill-opacity="0.8"')
            + rect(36, 86, 56, 18, 6, "url(#bezel)", "#000000", 2) + "".join(rect(43 + i * 12, 90, 6, 10, 2, "#DADAE0") for i in range(4)))


def warning():
    d = "M64 10 Q70 10 74 17 L120 100 Q125 116 110 118 L18 118 Q3 116 8 100 L54 17 Q58 10 64 10Z"
    return pin(d, "yellow") + path("M64 18 L84 54 Q64 62 44 54Z", "url(#gloss)", extra=' fill-opacity="0.7"') + path("M56 44 L72 44 L68 82 L60 82Z", INK, INK, 4) + circle(64, 100, 7.5, INK)


THINGS = {
    "2764": heart(), "1F9E1": heart("orange"), "1F49B": heart("yellow"), "1F49A": heart("green"), "1F499": heart("blue"), "1F49C": heart("purple"), "1F5A4": heart("black"),
    "1F90D": heart("white"), "1F90E": heart("brown"), "1FA77": heart("pink"), "1FA75": heart("sky"), "1FA76": heart("grey"), "1F494": broken(),
    "2B50": star(), "1F525": flame(), "1F4A5": burst(), "2728": spark(50, 72, 46) + spark(98, 30, 26) + spark(100, 100, 20), "1F4AF": hundred(), "1F440": looking(), "1F4AC": bubble(),
    "1F480": skull(), "1F916": robot(), "1F6A9": flag(), "1F4E3": megaphone(), "1F528": hammer(), "1F527": wrench(), "1F6E0": wrench() + hammer(), "262D": hammer_and_sickle(), "2699": gear(), "1F3ED": factory(), "1F33E": wheat(), "1F339": rose(),
    "1F4D6": book(), "1F4DD": memo(), "1F4C5": calendar(), "1F4A1": bulb(), "1F512": lock(), "1F513": lock(True), "1F511": key(), "1F514": bell(), "1F3C6": trophy(), "1F680": rocket(), "2615": coffee(),
    "2600": sun(), "2601": f'<g transform="translate(-4 -2) scale(1.06)">{path(CLOUD, "url(#porcelain)", "#5C5C66", 4)}{ell(56, 50, 20, 9, "url(#gloss)")}</g>', "1F319": pin("M84 10 C52 16 34 40 38 68 C42 96 68 114 100 104 C84 124 52 126 30 106 C4 82 6 40 34 18 C48 8 68 4 84 10Z", "yellow"), "1F308": rainbow(),
    "2705": rect(8, 8, 112, 112, 26, "url(#e-green)", ENAMEL["green"][3], 5) + rect(14, 13, 100, 46, 20, "url(#gloss)", extra=' fill-opacity="0.55"') + line("M34 66 L56 88 L96 42", 15, "#FFFFFF"),
    "274C": pin("M12 32 Q22 10 40 20 L64 44 L88 20 Q106 10 116 32 Q118 38 108 46 L86 66 L108 88 Q118 98 108 108 Q98 118 88 108 L64 86 L40 108 Q30 118 20 108 Q10 98 20 88 L42 66 L20 46 Q10 38 12 32Z", "crimson"),
    "26A0": warning(), "2757": bang(64, "crimson"), "203C": bang(36, "crimson") + bang(92, "crimson"),
    "2753": line("M36 40 Q36 14 64 14 Q92 14 92 38 Q92 52 76 60 Q64 66 64 80", 25, "#4A0410") + line("M36 40 Q36 14 64 14 Q92 14 92 38 Q92 52 76 60 Q64 66 64 80", 18, "#E0182F") + line("M37 34 Q40 13 64 12", 5, "#FFB8C0") + circle(64, 108, 12, "url(#e-crimson)", ENAMEL["crimson"][3], 3),
    "26D4": sign(rect(26, 52, 76, 24, 7, "url(#paper-w)", "#4A0410", 2.5), "crimson"),
}

ART = {**FACES, **HANDS, **THINGS}


def svg(body):
    # the font's pictures are 136 × 128: the drawing in the middle, a little room round it as in the rest of the font
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="-4 0 136 128" width="136" height="128"><defs>{DEFS}{MORE}</defs>'
            f'<g transform="translate(2.5 2.5) scale(0.961)">{body}</g></svg>')


def draw(item):
    code, body = item
    out = os.path.join(OUT, code.lower() + ".png")
    subprocess.run(["rsvg-convert", "-o", out], input=svg(body).encode(), check=True)
    return out


def sheet(files, out):
    from PIL import Image
    cols = 16
    rows = (len(files) + cols - 1) // cols
    big = Image.new("RGB", (cols * 72, rows * 72 * 2 + rows * 40), "#1C1C1F")
    big.paste("#F6F6F8", (0, rows * 72, cols * 72, rows * 144))
    for i, f in enumerate(files):
        im = Image.open(f).convert("RGBA")
        x, y = i % cols * 72 + 2, i // cols * 72 + 4
        a = im.resize((68, 64), Image.LANCZOS)
        big.paste(a, (x, y), a)
        big.paste(a, (x, y + rows * 72), a)
        for s, dx in ((32, 0), (20, 40)):
            b = im.resize((round(s * 136 / 128), s), Image.LANCZOS)
            big.paste(b, (x + dx, rows * 144 + i // cols * 40 + 4), b)
    big.save(out)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    with ThreadPoolExecutor() as pool:
        made = list(pool.map(draw, ART.items()))
    print(len(made), "emoji in", os.path.relpath(OUT, ROOT))
    if "--sheet" in sys.argv:
        sheet(made, sys.argv[sys.argv.index("--sheet") + 1])
