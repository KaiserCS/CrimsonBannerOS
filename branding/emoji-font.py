#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes "Crimson Emoji", the system's emoji font: Noto Color Emoji with our own drawings (assets/emoji) in it.

    python3 branding/emoji-font.py OUT.ttf [NotoColorEmoji.ttf]

The packages run this when they're built, on the font in Arch's noto-fonts-emoji. It is one whole font rather than ours
in front of Noto's because an emoji can be several characters (a face with a skin tone, a family, a heart on fire), and
those only join up inside one font. The result is a changed version of Noto Color Emoji, so it stays under the SIL Open
Font License 1.1 and has a name of its own. Needs python-fonttools.
"""
import copy
import os
import sys

from fontTools.ttLib import TTFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = os.path.join(ROOT, "assets", "emoji")
NOTO = "/usr/share/fonts/noto/NotoColorEmoji.ttf"
NAME = "Crimson Emoji"
ADDED = (0x262D,)  # the hammer and sickle, which Unicode doesn't count as an emoji, so Noto's font has none


def ligatures(font):
    """The glyph each sequence of glyphs joins into."""
    found = {}
    for lookup in font["GSUB"].table.LookupList.Lookup:
        for sub in lookup.SubTable:
            sub = getattr(sub, "ExtSubTable", sub)
            for first, ligs in getattr(sub, "ligatures", {}).items():
                for lig in ligs:
                    found.setdefault((first, *lig.Component), lig.LigGlyph)
    return found


def add(font, code):
    """A glyph for a character the font lacks, with the measures and, until it gets its own, the picture of the star."""
    like, name = font.getBestCmap()[0x2B50], f"uni{code:04X}"
    font.setGlyphOrder([*font.getGlyphOrder(), name])
    for table in ("hmtx", "vmtx"):
        font[table][name] = font[table][like]
    for table in font["cmap"].tables:
        if table.isUnicode() and table.cmap:
            table.cmap[code] = name
    pictures = font["CBDT"].strikeData[0]
    pictures[name] = copy.deepcopy(pictures[like])
    font["CBLC"].strikes[0].indexSubTables[-1].names.append(name)


def make(noto, out):
    font = TTFont(noto)
    if "CBDT" not in font:
        sys.exit(f"{noto}: not a font of pictures (CBDT), so ours can't be put in it")
    for code in ADDED:
        if code not in font.getBestCmap():
            add(font, code)
    cmap, joined = font.getBestCmap(), ligatures(font)
    pictures = font["CBDT"].strikeData[0]
    count = 0
    for name in sorted(os.listdir(ART)):
        if not name.endswith(".png"):
            continue
        codes = [int(c, 16) for c in name[:-4].split("-")]
        glyphs = tuple(cmap.get(c) for c in codes)
        glyph = glyphs[0] if len(glyphs) == 1 else joined.get(glyphs)
        if glyph not in pictures:
            sys.exit(f"{name}: no such emoji in {noto}")
        with open(os.path.join(ART, name), "rb") as f:
            data = f.read()
        size = int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")
        old = pictures[glyph].metrics
        if size != (old.width, old.height):
            sys.exit(f"{name}: {size[0]} × {size[1]}, and the font's pictures are {old.width} × {old.height}")
        pictures[glyph].imageData = data
        count += 1
    names = font["name"]
    for record in list(names.names):
        if record.nameID in (1, 4, 16):
            record.string = NAME
        elif record.nameID == 3:
            record.string = f"{NAME}, from {names.getDebugName(5)}"
        elif record.nameID == 6:
            record.string = "CrimsonEmoji"
        elif record.nameID == 0:
            record.string = f"{record.toUnicode()} Changed by the Crimson Banner OS project: {count} pictures replaced or added."
    font.save(out)
    print(f"{out}: {NAME}, {count} of our own pictures")


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    make(sys.argv[2] if len(sys.argv) == 3 else NOTO, sys.argv[1])
