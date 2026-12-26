#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Crimson Banner OS's pictures, made from the SVG sources in branding/src (branding/README.md).

    python3 branding/render.py          everything, into the places the shell, the packages and the ISOs take them from

Needs rsvg-convert (librsvg) and Python's Pillow and NumPy. The results are committed, so building Crimson Banner OS
doesn't need any of this: run it again only after changing a source.
"""
import io
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "branding", "src")


def svg(name, width, height=None):
    """An SVG source drawn at a size, as an RGBA picture."""
    args = ["rsvg-convert", "-w", str(width)] + (["-h", str(height)] if height else []) + [os.path.join(SRC, name)]
    return Image.open(io.BytesIO(subprocess.run(args, check=True, capture_output=True).stdout)).convert("RGBA")


def grain(im, amount=2.2, seed=7):
    """A very fine, fixed grain over a picture, so its smooth gradients don't show bands on a screen."""
    a = np.asarray(im.convert("RGB"), dtype=np.float32)
    noise = np.random.default_rng(seed).normal(0, amount, a.shape[:2])[..., None]
    return Image.fromarray(np.clip(a + noise, 0, 255).astype(np.uint8))


def save(im, *parts, **kw):
    path = os.path.join(ROOT, *parts)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if path.endswith(".jpg"):
        im.convert("RGB").save(path, quality=kw.get("quality", 90), optimize=True, progressive=True)
    else:
        im.save(path, optimize=True)
    print(os.path.relpath(path, ROOT), im.size)


def icon(size):
    """The app icon: the mark on its graphite tile."""
    tile = svg("tile.svg", size)
    m = int(size * 0.765)
    mark = svg("mark.svg", m)
    tile.alpha_composite(mark, ((size - m) // 2, (size - m) // 2))
    return tile


def avatar(size):
    """A new account's picture: a plain figure on a crimson disc."""
    scale = 4
    s = size * scale
    im = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse((0, 0, s - 1, s - 1), fill=(200, 16, 46, 255))
    shade = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(shade).ellipse((0, s * 0.35, s - 1, s * 1.6), fill=(90, 4, 18, 90))
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, s - 1, s - 1), fill=255)
    im.paste(Image.alpha_composite(im, shade), (0, 0), mask)
    white = (255, 255, 255, 235)
    d = ImageDraw.Draw(im)
    d.ellipse((s * 0.34, s * 0.18, s * 0.66, s * 0.50), fill=white)                       # head
    body = Image.new("L", (s, s), 0)
    ImageDraw.Draw(body).ellipse((s * 0.17, s * 0.56, s * 0.83, s * 1.22), fill=255)       # shoulders
    body = Image.composite(body, Image.new("L", (s, s), 0), mask)
    im.paste(Image.new("RGBA", (s, s), white), (0, 0), body)
    return im.resize((size, size), Image.LANCZOS)


# Account pictures to choose from (Settings → Account): an emblem from branding/src/avatars on a disc of its colour
AVATARS = [("star", (200, 16, 46)), ("sun", (222, 132, 24)), ("flower", (200, 70, 118)), ("heart", (212, 62, 50)),
           ("leaf", (46, 128, 70)), ("mountains", (62, 96, 142)), ("waves", (22, 128, 140)), ("cat", (66, 66, 74)),
           ("book", (44, 62, 122)), ("music", (146, 98, 48)), ("rocket", (100, 68, 160))]


def avatar_choice(name, colour, size):
    """One of the pictures to choose from: the emblem, lifted by a soft shadow, on a disc lit from above."""
    s = size * 2
    y, x = np.mgrid[0:s, 0:s].astype(np.float32) / s
    light = np.clip(1 - np.sqrt((x - 0.5) ** 2 + (y - 0.2) ** 2) / 0.95, 0, 1)
    c = np.array(colour, np.float32)
    rgb = c * (0.62 + 0.55 * light[..., None]) + 255 * 0.10 * (light[..., None] ** 3)
    disc = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)).convert("RGBA")
    mark = svg(f"avatars/{name}.svg", s)
    shadow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    shadow.putalpha(mark.getchannel("A").point(lambda a: a * 0.35))
    disc.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(s * 0.012)), (0, int(s * 0.012)))
    disc.alpha_composite(mark)
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, s - 1, s - 1), fill=255)
    out = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    out.paste(disc, (0, 0), mask)
    return out.resize((size, size), Image.LANCZOS)


def panel_backdrop(w, h, glow=(0.75, 0.45), line=None):
    """The deck's graphite, lit by a soft crimson glow (and, if asked, its red line of light at a height)."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    top, bottom = np.array([28, 28, 31], np.float32), np.array([8, 8, 9], np.float32)
    a = top + (bottom - top) * (y / h)[..., None]
    gx, gy = glow
    r = np.sqrt(((x / w - gx) * w / h) ** 2 + (y / h - gy) ** 2)
    a += np.array([196, 20, 28], np.float32) * (0.32 * np.clip(1 - r / 0.75, 0, 1) ** 2)[..., None]
    if line is not None:
        ly = line * h
        fade = np.clip(1 - np.abs(x / w - 0.5) / 0.42, 0, 1) ** 1.5
        core = np.exp(-((y - ly) / (h * 0.004)) ** 2) * fade
        halo = np.exp(-((y - ly) / (h * 0.04)) ** 2) * fade * 0.35
        a += np.array([240, 32, 40], np.float32) * (core + halo)[..., None]
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def font(size):
    from PIL import ImageFont
    for f in ("/usr/share/fonts/TTF/DejaVuSans-Bold.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"):
        if os.path.exists(f):
            return ImageFont.truetype(f, size)
    return None


def splash(w, h):
    """The BIOS boot menu's picture: the deck's graphite, the mark and the name above the menu."""
    im = panel_backdrop(w, h, glow=(0.5, 0.18), line=0.40)
    m = int(h * 0.22)
    mark = svg("mark.svg", m)
    im.paste(mark, ((w - m) // 2, int(h * 0.06)), mark)
    d = ImageDraw.Draw(im)
    f = font(int(h * 0.042))
    text = "CRIMSON BANNER OS"
    tw = d.textlength(text, font=f) if f else len(text) * 6
    d.text(((w - tw) / 2, int(h * 0.30)), text, fill=(232, 233, 236), font=f)
    return im


def welcome(w, h):
    """The installer's welcome picture: the name on the left, the banner on the right."""
    im = panel_backdrop(w, h, glow=(0.78, 0.4))
    m = int(h * 0.92)
    mark = svg("mark.svg", m)
    im.paste(mark, (w - m - int(w * 0.04), (h - m) // 2), mark)
    d = ImageDraw.Draw(im)
    d.text((int(w * 0.06), int(h * 0.34)), "Crimson Banner OS", fill=(240, 240, 242), font=font(int(h * 0.13)))
    d.text((int(w * 0.06), int(h * 0.56)), "FREE SOFTWARE · YOURS TO KEEP", fill=(240, 32, 40), font=font(int(h * 0.05)))
    return im


def login_backdrop():
    """The login screen's backdrop: the default wallpaper (branding/photos.py makes it), out of focus and dimmed, so the
    clock and the sign-in card stand out."""
    with Image.open(os.path.join(ROOT, "assets", "wallpapers", "cone-nebula-4k.jpg")) as im:
        bg = im.convert("RGB").resize((1920, 1080), Image.LANCZOS)
    bg = bg.filter(ImageFilter.GaussianBlur(14))
    bg = Image.blend(bg, Image.new("RGB", bg.size, (6, 6, 7)), 0.35)
    return grain(bg, 1.8, seed=11)


def main():
    if subprocess.run(["which", "rsvg-convert"], capture_output=True).returncode != 0:
        sys.exit("rsvg-convert is missing: install librsvg (pacman -S librsvg)")

    # the wallpapers (installed to /usr/share/backgrounds/crimson-banner; Wallpapers lists them as the collection,
    # and the banner is the desktop's until another is chosen)
    papers = {}
    for name in ("banner", "folds", "deck", "daylight"):
        papers[name] = grain(svg(f"wallpaper-{name}.svg", 3840, 2160))
        save(papers[name], "assets", "wallpapers", f"crimson-{name}-4k.jpg")

    save(login_backdrop(), "assets", "login-bg.jpg", quality=88)

    # the mark, the icon and a new account's picture
    save(svg("mark.svg", 512), "branding", "mark-512.png")
    save(icon(512), "branding", "icon-512.png")
    save(avatar(256), "assets", "avatar.png")
    for name, colour in AVATARS:
        save(avatar_choice(name, colour, 256), "assets", "avatars", name + ".png")

    # every app's icon (AppIcons): the Start menu, taskbar, switcher, notifications, Settings and the desktop
    for f in sorted(os.listdir(os.path.join(SRC, "apps"))):
        if f.endswith(".svg"):
            save(svg(f"apps/{f}", 128), "assets", "apps", f[:-4] + ".png")

    # the parts of a computer, in Task Manager's Specifications (64 px there, twice that for sharp screens)
    for f in sorted(os.listdir(os.path.join(SRC, "parts"))):
        if f.endswith(".svg"):
            save(svg(f"parts/{f}", 128), "utilities", "data", "parts", f[:-4] + ".png")
    save(icon(128), "utilities", "data", "parts", "system.png")

    # our own apps in Software (apps/*): their icons
    save(svg("app-planner.svg", 256), "apps", "planner", "icon.png")
    save(svg("app-archive.svg", 256), "apps", "archive", "icon.png")
    save(svg("app-atlas.svg", 256), "apps", "atlas", "icon.png")
    save(svg("app-news.svg", 256), "apps", "news", "icon.png")
    save(svg("app-council.svg", 256), "apps", "council", "icon.png")
    save(svg("app-weather.svg", 256), "apps", "weather", "icon.png")
    save(svg("app-theater.svg", 256), "apps", "theater", "icon.png")
    save(svg("app-models.svg", 256), "apps", "models", "icon.png")
    save(svg("app-assistant.svg", 256), "apps", "models", "assistant.png")
    save(svg("app-resources.svg", 256), "apps", "resources", "icon.png")
    save(svg("app-quizzes.svg", 256), "apps", "quizzes", "icon.png")
    save(svg("app-lessons.svg", 256), "apps", "lessons", "icon.png")
    save(svg("app-whiteboard.svg", 256), "apps", "whiteboard", "icon.png")
    save(svg("app-folio.svg", 256), "apps", "folio", "icon.png")
    save(svg("app-sitebuilder.svg", 256), "apps", "sitebuilder", "icon.png")
    save(svg("app-encyclopedia.svg", 256), "apps", "encyclopedia", "icon.png")
    save(svg("app-quotes.svg", 256), "apps", "quotes", "icon.png")

    # the installer ISO: the boot menu and Calamares
    save(splash(640, 480), "iso", "profile", "syslinux", "splash.png")
    save(svg("mark.svg", 256), "iso", "calamares", "branding", "crimson", "logo.png")
    save(welcome(800, 300), "iso", "calamares", "branding", "crimson", "welcome.png")


if __name__ == "__main__":
    main()
