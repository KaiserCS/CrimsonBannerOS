#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""News's masthead picture: printers at a hand press, from an old woodcut, the sheet on the press crimson.

    python3 branding/news-press.py      writes apps/news/data/press-dark.png and press-light.png

The woodcut (src/news-press.svg) is "Early printing press", drawn as a vector by Firkin for Openclipart from a picture
in Henry Dulcken's "The Illustrated History of England" (1888): https://openclipart.org/detail/272404, CC0 1.0.

It's a tall picture and the masthead is a low one, so only the press's working part is kept, from its head beam to the
sheet, and the room behind the printers is cut away. Both pictures keep the light as it was cut: for the light theme
the figures are white with black lines, and for the dark one the lines are left clear, so the page shows through them.
Needs rsvg-convert (librsvg), Pillow and NumPy. The results are committed: run it again only after a change here.
"""
import io
import os
import subprocess

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CRIMSON, PALE = (206, 24, 52), (244, 243, 240)
LIT, WHITE, INK = (244, 243, 240), (255, 255, 255), (24, 24, 26)
HEIGHT = 420            # three times the height it's drawn at, for screens at up to 300%

# Everything below is in units of the woodcut drawn 1410 wide.
WIDTH = 1410
SCALE = 2               # it's worked on at twice that
BOX = (26, 336, 1378, 1242)
# what's kept: the pressman, the inker, the press, the copy on its stand and the compositor at the case
OUTLINE = [
    (22, 1242), (22, 545), (62, 522), (122, 532), (132, 572), (150, 592), (166, 545), (182, 470), (208, 428), (262, 418),
    (318, 432), (342, 480), (340, 545), (330, 562), (372, 570), (412, 592), (438, 650), (442, 440), (450, 356), (482, 349),
    (720, 345), (944, 337), (962, 350), (962, 432), (984, 436), (984, 600), (1016, 604),
    (1016, 424), (1080, 430), (1084, 390), (1100, 390), (1106, 432), (1164, 450), (1164, 612), (1240, 618), (1262, 680),
    (1290, 672), (1264, 612), (1266, 530), (1300, 500), (1340, 468), (1388, 450), (1388, 1242)]
# the wall seen through the press, left and right of the screw, and between the bar and the screw
OPENINGS = [
    [(483, 734), (485, 520), (506, 484), (548, 450), (700, 450), (708, 520), (722, 534), (558, 734)],
    [(766, 452), (850, 452), (886, 490), (895, 560), (895, 734), (790, 734), (792, 640), (762, 612), (752, 540)],
    [(704, 600), (690, 640), (654, 668), (652, 728), (622, 728)],
]
# the sheet on the press, its corners from the top left round
SHEET = [(556, 1072), (956, 1068), (1022, 1160), (606, 1164)]
# the page printed on it, across and down the sheet from 0 to 1: a headline over two columns
PRINT = [(0.1, 0.16, 0.9, 0.32)] + [(x, y, x + 0.37, y + 0.07) for x in (0.1, 0.53) for y in (0.46, 0.62, 0.78)]


def on_sheet(u, v):
    a, b, c, d = (np.array(p, dtype=float) for p in SHEET)
    return tuple((1 - v) * ((1 - u) * a + u * b) + v * ((1 - u) * d + u * c))


def mask(shapes, size, holes=()):
    m = Image.new("L", size, 0)
    draw = ImageDraw.Draw(m)
    for fill, group in ((255, shapes), (0, holes)):
        for shape in group:
            draw.polygon([(x * SCALE, y * SCALE) for x, y in shape], fill=fill)
    return np.asarray(m, dtype=float) / 255


def save(colour, alpha, name):
    """Scaled with the colour weighted by its alpha, so the edges keep their colour."""
    left, top, right, bottom = (v * SCALE for v in BOX)
    layers = np.concatenate([colour * alpha[..., None], alpha[..., None] * 255], 2).astype(np.float32)[top:bottom, left:right]
    size = (round((right - left) * HEIGHT / (bottom - top)), HEIGHT)
    layers = [np.asarray(Image.fromarray(layers[..., i]).resize(size, Image.LANCZOS)) for i in range(4)]
    a = np.clip(layers[3], 0, 255)
    rgb = [np.clip(layer * 255 / np.maximum(a, 1), 0, 255) for layer in layers[:3]]
    out = os.path.join(ROOT, "apps", "news", "data", name)
    Image.fromarray(np.stack(rgb + [a], 2).astype(np.uint8)).save(out, optimize=True)


def main():
    drawn = subprocess.run(["rsvg-convert", "-w", str(WIDTH * SCALE), "-b", "white",
                            os.path.join(ROOT, "branding", "src", "news-press.svg")], check=True, capture_output=True)
    page = Image.open(io.BytesIO(drawn.stdout)).convert("L")
    light = np.asarray(page, dtype=float) / 255
    kept = mask([OUTLINE], page.size, OPENINGS)
    sheet = mask([SHEET], page.size)[..., None]
    lines = mask([[on_sheet(x, y), on_sheet(r, y), on_sheet(r, b), on_sheet(x, b)] for x, y, r, b in PRINT], page.size)[..., None]
    printed = np.array(CRIMSON) * (1 - lines) + np.array(PALE) * lines
    save(np.array(LIT) * (1 - sheet) + printed * sheet, light * kept, "press-dark.png")
    paper = np.array(WHITE) * (1 - sheet) + printed * sheet
    save(np.array(INK) * (1 - light[..., None]) + paper * light[..., None], kept, "press-light.png")


main()
