#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""News's masthead picture: William Bullock's web press of 1865, from an old engraving, its paper crimson.

    python3 branding/news-press.py      writes apps/news/data/press-dark.png and press-light.png

The engraving (src/news-press.jpg) is from Robert Hoe, "A Short History of the Printing Press" (New York, 1902), as
Project Gutenberg scanned it (ebook 63545). It's in the public domain in the United States.

Both pictures keep the press as it was printed, white where it's lit. The paper round it and in its openings is
taken away: for the light theme only ink is drawn, for the dark one only what the ink left white.
Needs Pillow and NumPy. The results are committed: run it again only after a change here.
"""
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CRIMSON = np.array([206, 24, 52.0])
LIT, INK = np.array([244, 243, 240.0]), np.array([24, 24, 24.0])
HEIGHT = 248            # twice the height it's drawn at, for screens at 200%

# Everything below is in pixels of the engraving at three times its size, cut off at the foot of the press.
SIZE = (1500, 579)
SIDES = (72, 1466)      # what's kept: the press's own width, so it ends where the masthead's rule does
# a point in the paper round the press, and in each opening that shows the paper behind it
OPENINGS = [(250, 0), (647, 184), (520, 213), (451, 259), (385, 461), (554, 453), (683, 439), (206, 521), (207, 553),
            (1360, 445), (1258, 442)]
# the floor, which the masthead's rule stands in for
FLOOR = [
    [(330, 505), (468, 505), (468, 579), (330, 579)],
    [(0, 480), (72, 480), (72, 579), (0, 579)],
    [(72, 480), (128, 480), (128, 545), (72, 545)],
    [(165, 566), (270, 543), (330, 538), (330, 579), (165, 579)],
    [(1432, 440), (1500, 440), (1500, 579), (1350, 579), (1350, 548), (1432, 548)],
]
# the paper: from the roll up to the bar, on to the top cylinder, and the roll itself
WEB = [
    [(163, 402), (415, 190), (520, 196), (428, 282), (290, 390)],
    [(440, 184), (800, 48), (826, 43), (782, 88), (548, 177)],
    [(187, 398), (295, 388), (326, 410), (328, 470), (318, 492), (195, 510)],
]
ROLL_END = (133, 398, 240, 510)


def soft(mask):
    return np.asarray(mask.filter(ImageFilter.GaussianBlur(1)), dtype=float) / 255


def polygons(shapes, ellipse=None):
    mask = Image.new("L", SIZE, 0)
    draw = ImageDraw.Draw(mask)
    for shape in shapes:
        draw.polygon(shape, fill=255)
    if ellipse:
        draw.ellipse(ellipse, fill=255)
    return mask


def openings(light):
    """The unprinted paper reached from each point of OPENINGS."""
    # thinned first, so it can't leak through a hairline gap in the drawing
    white = Image.fromarray(((light > 0.93) * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(5))
    for x, y in OPENINGS:
        if white.getpixel((x, y)) == 0:
            raise SystemExit(f"no paper at {x},{y}")
        if white.getpixel((x, y)) == 255:
            ImageDraw.floodfill(white, (x, y), 128)
    found = Image.fromarray(((np.asarray(white) == 128) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(13))
    return Image.fromarray(np.where(light > 0.55, np.asarray(found), 0).astype(np.uint8))


def save(colour, alpha, name):
    """Scaled with the colour weighted by its alpha, so the edges keep their colour."""
    alpha = np.clip(alpha, 0, 1)[..., None]
    left, right = SIDES
    size = (round((right - left) * HEIGHT / SIZE[1]), HEIGHT)
    layers = np.concatenate([colour * alpha, alpha * 255], 2).astype(np.float32)[:, left:right]
    layers = [np.asarray(Image.fromarray(layers[..., i]).resize(size, Image.LANCZOS)) for i in range(4)]
    a = np.clip(layers[3], 0, 255)
    rgb = [np.clip(layer * 255 / np.maximum(a, 1), 0, 255) for layer in layers[:3]]
    out = os.path.join(ROOT, "apps", "news", "data", name)
    Image.fromarray(np.stack(rgb + [a], 2).astype(np.uint8)).save(out, optimize=True)


def main():
    page = Image.open(os.path.join(ROOT, "branding", "src", "news-press.jpg")).convert("L")
    page = page.crop((0, 0, SIZE[0] // 3, SIZE[1] // 3)).resize(SIZE, Image.LANCZOS)
    light = np.clip((np.asarray(page, dtype=float) - 22) / 214, 0, 1)
    ink = 1 - light
    press = (1 - soft(openings(light))) * (1 - soft(polygons(FLOOR)))
    web = soft(polygons(WEB, ROLL_END)) * press
    w = web[..., None]
    save(LIT * (1 - w) + CRIMSON * w, light * press * (1 - web) + web * (0.45 + 0.55 * light), "press-dark.png")
    save(INK * (1 - w) + CRIMSON * (1 - 0.62 * ink[..., None]) * w,
         np.maximum(ink * (1 - soft(polygons(FLOOR))), web), "press-light.png")


main()
