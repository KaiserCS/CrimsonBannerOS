#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The photographs and the painting in the wallpaper collection, cut to 4K and coloured (branding/README.md).

    python3 branding/photos.py FOLDER    the originals, named as in PICTURES; writes assets/wallpapers

The originals aren't in the repository: download each from its page into FOLDER. Their makers, licences and pages are
in assets/wallpapers/credits.txt, which Wallpapers shows. The results are committed, so building needs none of this.
Needs Pillow, with LittleCMS.
"""
import io
import os
import sys

from PIL import Image, ImageCms, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "wallpapers")
SIZE = (3840, 2160)

# a picture's tones in the house colours: graphite, crimson's shades, then a warm white
TONES = [(0, (9, 9, 10)), (45, (24, 18, 21)), (90, (84, 10, 24)), (140, (160, 14, 38)), (185, (214, 26, 52)),
         (222, (244, 120, 124)), (255, (255, 244, 240))]

# the wallpaper: the original's file and where it's from, then where the 16:9 cut sits (0 to 1, across and down) and,
# for a recoloured one, how much of the house colours, the darkest and brightest tones kept, the curve, and smoothing
PICTURES = {
    # https://esahubble.org/images/heic0206c/ (Fullsize Original as JPEG)
    "cone-nebula": ("heic0206c.jpg", (0.5, 0.12), (1.0, 30, 235, 1.25, 3)),
    # https://esahubble.org/images/heic2007a/ (Publication JPEG)
    "blazing-starbirth": ("heic2007a.jpg", (0.5, 0.4), (0.95, 14, 235, 1.0, 0)),
    # https://www.eso.org/public/images/eso1340a/ (Publication JPEG)
    "prawn-nebula": ("eso1340a.jpg", (0.5, 0.45), (0.92, 25, 245, 1.15, 0)),
    # https://commons.wikimedia.org/wiki/File:Flatirons_Sunrise.jpg (3840 pixels wide)
    "flatirons": ("flatirons.jpg", (0.5, 0.2), None),
    # https://www.eso.org/public/images/uhd_img1228_babak_cc/ (Large JPEG)
    "paranal-sunset": ("uhd_img1228_babak_cc.jpg", (0.05, 0.0), None),
    # https://www.clevelandart.org/art/1965.233 (the print-size JPEG)
    "twilight": ("1965.233_print.jpg", (0.5, 0.6), None),
}
# a little less than the whole width, past the scan's edge or the sun
ZOOM = {"paranal-sunset": 0.98, "twilight": 0.98}


def load(path):
    """A picture in sRGB, whatever its own colour profile."""
    im = Image.open(path)
    profile = im.info.get("icc_profile")
    im = im.convert("RGB")
    if profile:
        im = ImageCms.profileToProfile(im, ImageCms.ImageCmsProfile(io.BytesIO(profile)), ImageCms.createProfile("sRGB"),
                                       outputMode="RGB")
    return im


def cut(im, across, down, zoom):
    w, h = im.size
    cw = min(w, h * SIZE[0] / SIZE[1]) * zoom
    ch = cw * SIZE[1] / SIZE[0]
    x, y = (w - cw) * across, (h - ch) * down
    return im.resize(SIZE, Image.LANCZOS, box=(x, y, x + cw, y + ch))


def curve(value, points):
    """The colour between the two points a value falls between."""
    for (a, ca), (b, cb) in zip(points, points[1:]):
        if value <= b:
            return [round(p + (q - p) * (value - a) / (b - a)) for p, q in zip(ca, cb)]
    return list(points[-1][1])


def recolour(im, amount, darkest, brightest, gamma, smooth):
    """The picture in crimson and graphite, from its light and its red."""
    if smooth:
        im = im.filter(ImageFilter.MedianFilter(smooth))
    light = Image.blend(im.convert("L"), im.getchannel("R"), 0.45)
    light = light.point([round(255 * min(1, max(0, (i - darkest) / (brightest - darkest))) ** gamma) for i in range(256)])
    table = [curve(i, TONES) for i in range(256)]
    house = Image.merge("RGB", [light.point([c[n] for c in table]) for n in range(3)])
    return Image.blend(im, house, amount)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    Image.MAX_IMAGE_PIXELS = 200_000_000             # Paranal's panorama is 75 million
    for name, (file, (across, down), colours) in PICTURES.items():
        im = cut(load(os.path.join(sys.argv[1], file)), across, down, ZOOM.get(name, 1))
        if colours:
            im = recolour(im, *colours)
        path = os.path.join(OUT, name + "-4k.jpg")
        im.save(path, quality=90, optimize=True, progressive=True)
        print(os.path.relpath(path), im.size)


if __name__ == "__main__":
    main()
