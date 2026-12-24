#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The abstract wallpapers, drawn from nothing but numbers to go with the pictures in the collection (branding/README.md).

    python3 branding/abstracts.py [NAME...] [--out FOLDER]    all of them, or those named; into assets/wallpapers

The same numbers make the same picture every time. The results are committed, so building needs none of this.
Needs Pillow and NumPy.
"""
import argparse
import os

import numpy as np
from PIL import Image, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "wallpapers")
W, H = 3840, 2160


def hexes(*colours):
    return np.array([[int(c[i:i + 2], 16) for i in (1, 3, 5)] for c in colours], np.float32)


def ramp(t, stops, colours):
    """A colour for each value of t, between the stops."""
    return np.stack([np.interp(t, stops, colours[:, c]).astype(np.float32) for c in range(3)], -1)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def cloud(seed, slope, size=2048, coarsest=1.0):
    """A square of cloudy noise from about -1 to 1 whose edges meet; a steeper slope is softer."""
    rng = np.random.default_rng(seed)
    f = np.hypot(np.fft.fftfreq(size)[:, None], np.fft.rfftfreq(size)[None]) * size
    f[0, 0] = 1
    spectrum = np.fft.rfft2(rng.standard_normal((size, size))) * f ** -slope * (f >= coarsest)
    spectrum[0, 0] = 0
    n = np.fft.irfft2(spectrum, (size, size)).astype(np.float32)
    return n / (2.2 * n.std())


def sample(tile, u, v):
    """The tile's value at each u, v (1 is once across it), between its points."""
    n = tile.shape[0]
    x, y = (u % 1) * n, (v % 1) * n
    i, j = x.astype(np.int32), y.astype(np.int32)
    fx, fy = x - i, y - j
    i, j, i1, j1 = i % n, j % n, (i + 1) % n, (j + 1) % n
    return (tile[j, i] * (1 - fx) + tile[j, i1] * fx) * (1 - fy) + (tile[j1, i] * (1 - fx) + tile[j1, i1] * fx) * fy


def waves(seed, x, parts=4, longest=1.6):
    """A smooth line along x, a few slow sines added up."""
    rng = np.random.default_rng(seed)
    return sum(np.sin(x * 2 * np.pi * (k + rng.uniform(0.6, 1)) / longest + rng.uniform(0, 6.3)) / (k + 1) ** 1.35
               for k in range(parts)).astype(np.float32)


def finish(rgb, name, folder, seed=3, amount=1.6):
    """Fine grain, so slow gradients don't band, and out as a JPEG."""
    noise = np.random.default_rng(seed).standard_normal(rgb.shape[:2], np.float32)[..., None] * amount
    im = Image.fromarray(np.clip(rgb + noise, 0, 255).astype(np.uint8))
    path = os.path.join(folder, f"crimson-{name}-4k.jpg")
    im.save(path, quality=90, optimize=True, progressive=True)
    print(os.path.relpath(path), im.size)


def grid():
    x = np.arange(W, dtype=np.float32) / H
    y = np.arange(H, dtype=np.float32) / H
    return x[None], y[:, None]


HOUSE = ([0, 0.16, 0.36, 0.58, 0.78, 0.92, 1], hexes("#09090A", "#170F13", "#540A18", "#A00E26", "#D61A34", "#F4787C", "#FFF4F0"))


def ember():
    """Veils of crimson gas on graphite: with the nebulae."""
    x, y = grid()
    soft, fine = cloud(5, 2.2, coarsest=2), cloud(8, 1.7, coarsest=2)
    u, v = x * 0.40 + 0.13, y * 0.40 + 0.31
    wu, wv = sample(soft, u * 0.8, v * 0.8), sample(soft, u * 0.8 + 0.37, v * 0.8 + 0.71)
    a, b = u + 0.075 * wu, v + 0.075 * wv
    light = np.zeros((H, W), np.float32)
    for k, (scale, sharp, power) in enumerate([(0.6, 3.6, 0.50), (1.0, 6, 0.40), (1.7, 9, 0.26)]):
        n = sample(fine, a * scale + 0.21 * k, b * scale + 0.43 * k)
        light += power * np.exp(-sharp * np.abs(n)) * (0.35 + 0.65 * smooth(-0.7, 0.8, sample(soft, a + 0.5 * k, b + 0.2)))
    # a band from the lower left to the upper right, the rest left dark for icons and windows
    band = np.exp(-(((y - 1.02 + 0.50 * x) + 0.13 * wu) / 0.34) ** 2)
    light = light * (0.05 + 1.15 * band) + 0.12 * band * smooth(-0.8, 1, wv)
    return ramp(np.clip(light, 0, 0.97), *HOUSE)


def threads(curves, spread=1.15):
    """Light from many thin curves (each a y for every x, and a brightness), added up."""
    light = np.zeros((H + 16, W), np.float32)
    cols = np.arange(W)
    for ys, power in curves:
        base = np.floor(ys).astype(np.int32)
        for d in range(-3, 5):
            r = base + d
            ok = (r >= -8) & (r < H + 8)
            np.add.at(light, (r[ok] + 8, cols[ok]), (power * np.exp(-((r - ys) / spread) ** 2 / 2))[ok])
    return light[8:-8]


def ribbon(seed, count, middle, swing, width, twist=1.0):
    """One ribbon of threads that turns over as it goes."""
    x = np.arange(W, dtype=np.float32) / H
    mid, turn, wide = waves(seed, x), waves(seed + 1, x, 3, 2.1), waves(seed + 2, x, 2, 2.6)
    for t in np.linspace(-1, 1, count):
        bend = t * np.cos(turn * 1.5 * twist + t * 0.9) * width * (1 + 0.35 * wide)
        glow = 0.45 + 0.55 * np.cos(t * 3 + turn * 2) ** 2
        yield (middle + swing * mid + bend) * H, (0.25 + 0.75 * (1 - abs(t))) * glow


def glow(light, radius):
    small = Image.fromarray(np.clip(light * 90, 0, 255).astype(np.uint8)).resize((W // 4, H // 4), Image.BOX)
    return np.asarray(small.filter(ImageFilter.GaussianBlur(radius / 4)).resize((W, H), Image.BICUBIC), np.float32) / 90


def threads_dark():
    """Ribbons of lit thread, the banner's cloth unpicked: with the banner and the nebulae."""
    x, y = grid()
    light = 0.30 * threads(ribbon(21, 190, 0.60, 0.13, 0.20)) + 0.16 * threads(ribbon(47, 130, 0.47, 0.17, 0.13, 1.5))
    light += 0.55 * glow(light, 60) + 0.35 * glow(light, 14)
    light *= 0.35 + 0.65 * smooth(-0.1, 0.9, x)
    back = 0.10 * np.exp(-(((x - 1.25) / 0.9) ** 2 + ((y - 0.55) / 0.5) ** 2))
    return ramp(1 - np.exp(-1.35 * (light + back)), *HOUSE)


def porcelain():
    """The same thread on white porcelain: for the light theme."""
    x, y = grid()
    ink = 0.26 * threads(ribbon(33, 170, 0.62, 0.12, 0.19)) + 0.12 * threads(ribbon(58, 120, 0.50, 0.15, 0.13, 1.4))
    ink = 1 - np.exp(-1.1 * (ink + 0.35 * glow(ink, 30)))
    ink *= 0.25 + 0.75 * smooth(0.0, 1.1, x)
    paper = ramp(np.clip(y + 0.12 * (x - 0.9), 0, 1), [0, 1], hexes("#F8F8FA", "#E2E1E7"))
    red = ramp(ink, [0, 0.5, 1], hexes("#EE8E98", "#D0203C", "#8E0C22"))
    k = np.clip(ink * 1.15, 0, 1)[..., None]
    return paper * (1 - k) + red * k


def strata():
    """Ridges one behind another under a burning sky: with Paranal Sunset."""
    x, y = grid()
    rgb = ramp(np.broadcast_to(y / 0.62, (H, W)), [0, 0.35, 0.7, 1], hexes("#F6D9A0", "#FBA94A", "#F2602A", "#C4242C"))
    sun = np.exp(-(((x - 1.32) / 0.55) ** 2 + ((y - 0.40) / 0.30) ** 2))[..., None]
    rgb = rgb + (np.array([255, 214, 130], np.float32) - rgb) * 0.55 * sun
    layers = 9
    top = hexes("#D8402E", "#B22A34", "#8A1E38", "#5F1A38", "#3E1834", "#28162C", "#181422", "#0F1019", "#0A0A0E")
    for k in range(layers):
        edge = 0.36 + 0.072 * k + (0.030 + 0.006 * k) * waves(100 + 7 * k, x + 0.3 * k, 5, 1.9 - 0.08 * k)
        d = y - edge
        body = top[k] + (top[min(k + 1, layers - 1)] - top[k]) * (smooth(0, 0.20, d) * 0.85)[..., None]
        rim = (np.exp(-np.clip(d, 0, None) / 0.012) * (0.30 - 0.028 * k) * (0.35 + 0.65 * np.exp(-((x - 1.32) / 0.6) ** 2)))[..., None]
        body = body + (np.array([255, 150, 80], np.float32) - body) * rim
        shade = (np.exp(np.clip(d, None, 0) / 0.03) * 0.16)[..., None]          # the ridge behind, dimmer near this one
        cover = np.clip(d * H + 0.5, 0, 1)[..., None]
        rgb = rgb * (1 - shade) * (1 - cover) + body * cover
    return rgb


def alpenglow():
    """Folded paper in the colours of first light on rock and snow: with Flatirons."""
    x, y = grid()
    rgb = ramp(np.broadcast_to(y, (H, W)), [0, 1], hexes("#8E93B8", "#D9B3BC"))
    # each sheet's edge passes through (px, py) at an angle; its colour runs from the edge inwards
    sheets = [(0.10, 0.50, -24, "#E9B7AE", "#B9737C"), (1.30, 0.22, 38, "#F0A58C", "#A8434A"), (0.55, 0.62, -33, "#E07A62", "#8C2A38"),
              (1.42, 0.60, 27, "#C94B44", "#6E1A2C"), (0.20, 0.86, -14, "#9C2C3A", "#45121F"), (1.20, 0.93, 11, "#5A1826", "#1C0E14")]
    for px, py, angle, near, far in sheets:
        s, c = np.sin(np.radians(angle)), np.cos(np.radians(angle))
        d = (y - py) * c - (x - px) * s
        along = (x - px) * c + (y - py) * s
        body = ramp(np.clip(d / 0.75 + 0.10 * along, 0, 1), [0, 1], hexes(near, far))
        body += (30 * np.exp(-np.clip(d, 0, None) / 0.0025))[..., None]          # light on the paper's edge
        shade = (0.42 * np.exp(np.clip(d, None, 0) / 0.055))[..., None]
        cover = np.clip(d * H + 0.5, 0, 1)[..., None]
        rgb = rgb * (1 - shade * (1 - cover)) * (1 - cover) + body * cover
    return rgb


def brushwork():
    """Paint drawn out along a slow wind, in a painter's dusk: with Twilight in the Wilderness."""
    w, h = W // 2, H // 2
    x = np.broadcast_to(np.arange(w, dtype=np.float32) / h, (h, w))
    y = np.broadcast_to(np.arange(h, dtype=np.float32)[:, None] / h, (h, w))
    wind, tint, bristle = cloud(31, 2.6, 512), cloud(32, 2.2, 512), cloud(33, 0.75, 1024, coarsest=24)
    # each point's paint is the average of the bristles upwind and downwind of it
    paint = np.zeros((h, w), np.float32)
    steps = 36
    for way in (1, -1):
        px, py = x, y
        for k in range(steps):
            a = 0.95 * sample(wind, px * 0.28, py * 0.45) - 0.10
            px, py = px + way * 0.006 * np.cos(a), py + way * 0.006 * np.sin(a)
            paint += sample(bristle, px * 0.55, py * 0.55) * (1 - k / steps)
    # then smoothed along the wind over one step, which hides the steps
    a = 0.95 * sample(wind, x * 0.28, y * 0.45) - 0.10
    smear = np.zeros_like(paint)
    for along in (np.arange(8) - 3.5) * 0.006 / 8 * h:
        smear += paint[np.clip(np.rint(y * h + along * np.sin(a)), 0, h - 1).astype(np.int32),
                       np.clip(np.rint(x * h + along * np.cos(a)), 0, w - 1).astype(np.int32)]
    paint = smear / smear.std()
    stops = [0, 0.14, 0.32, 0.50, 0.62, 0.69, 0.76, 0.86, 1]
    colours = hexes("#2B5056", "#3A2A2E", "#7A1C20", "#A92A20", "#CE5A28", "#DDAE52", "#5C5430", "#22231A", "#0D0E0C")
    rgb = ramp(y + 0.13 * sample(tint, x * 0.4, y * 0.9) + 0.022 * paint, stops, colours) * (1 + 0.13 * paint)[..., None]
    im = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)
    return np.asarray(im, np.float32)


DRAWN = {"ember": ember, "threads": threads_dark, "porcelain": porcelain, "strata": strata, "alpenglow": alpenglow, "brushwork": brushwork}


def main():
    a = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    a.add_argument("names", nargs="*", help=", ".join(DRAWN))
    a.add_argument("--out", default=OUT)
    args = a.parse_args()
    for name in args.names or DRAWN:
        if name not in DRAWN:
            a.error(f"no picture called {name}")
        finish(DRAWN[name](), name, args.out)


if __name__ == "__main__":
    main()
