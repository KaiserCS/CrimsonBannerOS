#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws the flags and seals of the union, the party, the services and the republics, and a sheet of each.

    python3 branding/flag-sheets.py

Runs flag-concept.py, republic-flags-scenic.py, republic-seals.py and plain-marks.py, then writes flag-sheet.png,
seal-sheet.png, seal-ink-sheet.png and badge-sheet.png to branding/ from their pictures. Needs what they need, and Pillow.
"""
import importlib
import os

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ORDER = ("new-england mid-atlantic new-dixie appalachia greater-florida great-lakes great-plains "
         "greater-texas vermilion cascadia pacifica alaska hawaii puerto-rico").split()
UNION = (("", "national", "National"), ("-party-gold", "party", "Party"), ("-army", "army", "Army"), ("-navy", "navy", "Navy"))
FACE = "/usr/share/fonts/noto/NotoSans-Black.ttf"


def sheet(name, ground, ink, big, small, gap, top, rest):
    """Four pictures in a row, and the republics in two rows of seven below."""
    wide = 7 * small[0] + 8 * gap
    label = 34 if ink else 0
    out = Image.new("RGB", (wide, big[1] + 2 * small[1] + 4 * gap + 3 * label), ground)
    pen = ImageDraw.Draw(out)

    def put(file, text, x, y, size):
        picture = Image.open(os.path.join(HERE, file + ".png")).convert("RGBA").resize(size, Image.LANCZOS)
        out.paste(picture, (x, y), picture)
        if ink:
            pen.text((x + size[0] / 2, y + size[1] + label * .6), text, font=ImageFont.truetype(FACE, 20), fill=ink, anchor="mm")

    space = (wide - 4 * big[0]) // 5
    for i, (file, text) in enumerate(top):
        put(file, text, space + i * (big[0] + space), gap, big)
    for i, (file, text) in enumerate(rest):
        put(file, text, gap + i % 7 * (small[0] + gap), big[1] + 2 * gap + label + i // 7 * (small[1] + gap + label), small)
    out.save(os.path.join(HERE, name), optimize=True)


def badges(every):
    """Each badge with its name, in colour and in one colour, and then at the sizes it is meant for, on light and on dark."""
    wide, sizes = 1980, (64, 48, 32, 24, 16)
    step, strip = wide // 18, sum(sizes) + 16 * (len(sizes) + 1)
    out = Image.new("RGB", (wide, 924 + 2 * strip), "#E9E3D3")
    pen = ImageDraw.Draw(out)

    def put(file, x, y, size):
        picture = Image.open(os.path.join(HERE, file + ".png")).convert("RGBA").resize((size, size), Image.LANCZOS)
        out.paste(picture, (x - size // 2, y), picture)

    for i, (slug, text) in enumerate(every):
        x, y = 110 + i % 9 * 220, i // 9 * 242
        put("badge-" + slug, x, y + 20, 180)
        pen.text((x, y + 220), text, font=ImageFont.truetype(FACE, 20), fill="#1C1C20", anchor="mm")
        put("badge-ink-" + slug, x, 484 + i // 9 * 220 + 10, 180)
    for n, ground in enumerate(("#FFFFFF", "#1C1C20")):
        top = 924 + n * strip
        out.paste(ground, (0, top, wide, top + strip))
        for i, (slug, _) in enumerate(every):
            y = top + 16
            for size in sizes:
                put("badge-" + slug, i * step + step // 2, y, size)
                y += size + 16
    out.save(os.path.join(HERE, "badge-sheet.png"), optimize=True)


def main():
    for script in ("flag-concept", "republic-flags-scenic", "republic-seals", "plain-marks"):
        importlib.import_module(script).main()
    places = {slug: place for slug, place, *_ in importlib.import_module("republic-flags").REPUBLICS}
    sheet("flag-sheet.png", "#3A3A40", "#F0F0F4", (580, 362), (320, 200), 20,
          [("flag-concept" + f, t) for f, _, t in UNION], [("flag-scenic-" + s, places[s]) for s in ORDER])
    sheet("seal-sheet.png", "#E9E3D3", None, (520, 520), (320, 320), 20,
          [("seal-" + f, t) for _, f, t in UNION], [("seal-" + s, places[s]) for s in ORDER])
    sheet("seal-ink-sheet.png", "#FFFFFF", None, (520, 520), (320, 320), 20,
          [("seal-ink-" + f, t) for _, f, t in UNION], [("seal-ink-" + s, places[s]) for s in ORDER])
    badges([(f, t) for _, f, t in UNION] + [(s, places[s]) for s in ORDER])


if __name__ == "__main__":
    main()
